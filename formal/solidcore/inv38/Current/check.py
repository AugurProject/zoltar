"""Check the pinned current LP source closure, layouts and complete mutation census."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
PAIR = 'contracts/trading/TwoWayConstantProductPair.sol'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def walk(node):
    if isinstance(node, dict):
        yield node
        for value in node.values():
            yield from walk(value)
    elif isinstance(node, list):
        for value in node:
            yield from walk(value)


def signature(node):
    return (node.get('name') or node['kind']) + '(' + ','.join(
        p['typeDescriptions']['typeString'] for p in node['parameters']['parameters']) + ')'


def compiler_input(path, data):
    text = data.decode('utf-8').replace('\r\n', '\n')
    if path.startswith('@openzeppelin/contracts/'):
        return text
    if path in ('contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol'):
        return text.replace('pragma solidity 0.8.35;', 'pragma solidity 0.8.39;', 1)
    if path.startswith('contracts/statoblast/openOracle/') and 'pragma solidity 0.8.28;' in text:
        return text.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
    return text


def source_output(repo, compiler):
    version = subprocess.check_output([compiler, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, 'Expected native solc 0.8.39')
    sys.path.insert(0, str(repo / 'formal/solidcore/shared'))
    from main_sources import main_compiler_sources
    profile = main_compiler_sources(repo / 'solidity')
    request = {'language': 'Solidity', 'sources': {p: {'content': s} for p, s in profile.items()},
               'settings': {'outputSelection': {'*': {'': ['ast']}, PAIR: {
                   'TwoWayConstantProductPair': ['abi', 'storageLayout', 'evm.methodIdentifiers']}}}}
    output = json.loads(subprocess.check_output([compiler, '--standard-json'], input=json.dumps(request),
                                              text=True, timeout=60))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    closure, pending = set(), [PAIR]
    while pending:
        path = pending.pop()
        if path in closure:
            continue
        closure.add(path)
        pending.extend(n['absolutePath'] for n in output['sources'][path]['ast']['nodes']
                       if n['nodeType'] == 'ImportDirective')
    for path in closure:
        backing = path
        if path.startswith('@'):
            require(path.startswith('@openzeppelin/contracts/'), 'Unknown compiler alias: ' + path)
            backing = ('contracts/statoblast/openOracle/openzeppelin/contracts/'
                       + path.removeprefix('@openzeppelin/contracts/'))
        actual = (repo / 'solidity' / backing).read_bytes()
        pinned = subprocess.check_output(['git', 'show', BASELINE + ':solidity/' + backing], cwd=repo)
        require(actual == pinned, 'Source drift: ' + backing)
        require(profile[path] == compiler_input(path, pinned), 'Compiler input drift: ' + path)
    return output, closure


def check(output):
    declarations = {n['id']: n for s in output['sources'].values() for n in s['ast']['nodes']
                    if n['nodeType'] == 'ContractDefinition'}
    pair = next(n for n in output['sources'][PAIR]['ast']['nodes'] if n.get('name') == 'TwoWayConstantProductPair')
    functions, variables = {}, {}
    for ident in pair['linearizedBaseContracts']:
        contract = declarations[ident]
        for node in contract['nodes']:
            if node['nodeType'] in ('FunctionDefinition', 'ModifierDefinition') and node.get('body'):
                functions[node['id']] = (contract['name'] + '.' + signature(node), node)
            if node['nodeType'] == 'VariableDeclaration' and node.get('stateVariable'):
                variables[node['id']] = contract['name'] + '.' + node['name']
    require(sum(name.startswith('ERC20._update(') for name, _ in functions.values()) == 1,
            'Unexpected LP update implementation')
    require(not any(name.endswith('._update(address,address,uint256)') and not name.startswith('ERC20.')
                    for name, _ in functions.values()), 'LP update override')

    def root(expr):
        if expr.get('nodeType') == 'Identifier':
            return variables.get(expr.get('referencedDeclaration'))
        if expr.get('nodeType') in ('IndexAccess', 'IndexRangeAccess'):
            return root(expr['baseExpression'])
        return None

    calls, writes = [], []
    for name, fn in functions.values():
        for node in walk(fn['body']):
            require(node.get('nodeType') != 'InlineAssembly', 'Assembly in LP runtime: ' + name)
            require(not (node.get('nodeType') == 'VariableDeclaration' and node.get('storageLocation') == 'storage'),
                    'Storage alias in LP runtime: ' + name)
            if node.get('nodeType') == 'FunctionCall':
                expr = node['expression']
                require(expr.get('memberName') != 'delegatecall', 'Delegatecall in LP runtime')
                ref = expr.get('referencedDeclaration')
                if ref in functions:
                    calls.append((name, functions[ref][0]))
            if node.get('nodeType') == 'Assignment':
                target = root(node['leftHandSide'])
                if target:
                    writes.append((name, target, node['operator']))
            if node.get('nodeType') == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = root(node['subExpression'])
                if target:
                    writes.append((name, target, node['operator']))
    update = 'ERC20._update(address,address,uint256)'
    expected_writes = [(update, 'ERC20._totalSupply', '+='), (update, 'ERC20._balances', '='),
                       (update, 'ERC20._totalSupply', '-='), (update, 'ERC20._balances', '+=')]
    require(sorted(w for w in writes if w[1] in ('ERC20._balances', 'ERC20._totalSupply')) == sorted(expected_writes),
            'Unexpected LP balance/supply writers')
    expected_mints = [('TwoWayConstantProductPair.initialize(uint256,uint256,uint256,address,uint256)',
                       'ERC20._mint(address,uint256)')] * 2 + [
        ('TwoWayConstantProductPair.addLiquidity(uint256,uint256,uint256,address,uint256)', 'ERC20._mint(address,uint256)')]
    expected_burns = [('TwoWayConstantProductPair.removeLiquidity(uint256,uint256,uint256,address,uint256)',
                       'ERC20._burn(address,uint256)')]
    require(sorted(c for c in calls if '._mint(' in c[1]) == sorted(expected_mints), 'Unexpected LP mint sites')
    require([c for c in calls if '._burn(' in c[1]] == expected_burns, 'Unexpected LP burn sites')
    require(sorted(c[0] for c in calls if c[1] == update) == sorted([
        'ERC20._mint(address,uint256)', 'ERC20._burn(address,uint256)', 'ERC20._transfer(address,address,uint256)']),
        'Unexpected update callers')
    contract = output['contracts'][PAIR]['TwoWayConstantProductPair']
    slots = {v['label']: (v['slot'], v['offset'], v['type']) for v in contract['storageLayout']['storage']}
    for name, slot, kind in [('_balances', '0', 't_mapping(t_address,t_uint256)'),
                             ('_allowances', '1', 't_mapping(t_address,t_mapping(t_address,t_uint256))'),
                             ('_totalSupply', '2', 't_uint256'), ('nonces', '5', 't_mapping(t_address,t_uint256)'),
                             ('entered', '6', 't_bool')]:
        require(slots.get(name) == (slot, 0, kind), 'Unexpected LP layout: ' + name)
    for name, selector in [('initialize(uint256,uint256,uint256,address,uint256)', 'c839113a'),
                            ('transferFrom(address,address,uint256)', '23b872dd')]:
        require(contract['evm']['methodIdentifiers'].get(name) == selector, 'Unexpected selector: ' + name)
    return len(functions), len(writes)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('repository', type=Path)
    cli.add_argument('compiler', type=Path)
    args = cli.parse_args()
    output, closure = source_output(args.repository.resolve(), args.compiler.resolve())
    functions, writes = check(output)
    print(f'LP source census verified {len(closure)} pinned compiler inputs, {functions} inherited bodies and {writes} storage writes')


if __name__ == '__main__':
    main()
