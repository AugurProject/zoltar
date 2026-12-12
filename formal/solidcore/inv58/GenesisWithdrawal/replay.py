"""Check the installed INV-58 Genesis withdrawal slice with native Lean and solc."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
BASELINE = '2241065fafd28c0d0d8f3fb701366a031be5d5fb'


def bind_genesis(opening, work, solc):
    solidcore = opening['SOLIDCORE']
    run, require = opening['run'], opening['require']
    inv59 = runpy.run_path(str(solidcore / 'inv59/replay.py'))
    path = 'contracts/GenesisReputationToken.sol'
    settings = json.loads(run('bun', '-e', '''
import {mainCompilerSettings, loadContractSources, createMainCompilerSources} from './solidity/ts/compile.ts'
console.log(JSON.stringify({settings: mainCompilerSettings,
  sources: Object.fromEntries(createMainCompilerSources(await loadContractSources()))}))
'''))
    sources = settings['sources']
    configuration = settings['settings']
    configuration['outputSelection'] = {'*': {'': ['ast']}, path: {'GenesisReputationToken': [
        'evm.deployedBytecode', 'evm.methodIdentifiers',
    ]}}
    request = {'language': 'Solidity', 'settings': configuration,
               'sources': {name: {'content': body} for name, body in sources.items()}}
    output = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    source = inv59['Source'](sources, output)
    nodes = inv59['nodes']
    erc20 = source.contracts['ERC20']
    for name in ('GenesisReputationToken', 'ReputationToken'):
        lineage = source.contracts[name]['linearizedBaseContracts']
        for method in ('transfer', '_transfer', '_update', 'balanceOf', 'totalSupply'):
            matches = [contract['id'] for contract in source.contracts.values()
                       if contract['id'] in lineage and contract['contractKind'] != 'interface'
                       and any(node.get('name') == method for node in contract['nodes'])]
            require(matches == [erc20['id']], f'Unexpected dispatch for {name}.{method}')
    source.body('ERC20', 'transfer', [
        'address owner = msg.sender', '_transfer(owner, to, value)', 'return true',
    ])
    source.body('ERC20', '_transfer', [
        "if (from == address(0)) { revert('ERC20 transfer sender must not be the zero address'); }",
        "if (to == address(0)) { revert('ERC20 transfer receiver must not be the zero address'); }",
        '_update(from, to, value)',
    ])
    source.body('ERC20', 'balanceOf', ['return _balances[account]'])
    source.body('ERC20', 'totalSupply', ['return _totalSupply'])
    for caller, callee in [('transfer', '_transfer'), ('_transfer', '_update'), ('balanceOf', '_balances')]:
        target = source.member('ERC20', callee)['id']
        require(any(node.get('referencedDeclaration') == target
                    for node in nodes(source.member('ERC20', caller)['body'])),
                f'Unresolved ERC20 edge {caller} → {callee}')
    update = source.member('ERC20', '_update')
    balance_field = source.member('ERC20', '_balances')['id']
    references = [source.text(node) for node in nodes(update['body']) if node['nodeType'] == 'IndexAccess'
                  and node['baseExpression'].get('referencedDeclaration') == balance_field]
    assignments = (node for node in nodes(update['body']) if node['nodeType'] == 'Assignment')
    writes = [source.text(node) for node in sorted(assignments, key=lambda node: int(node['src'].split(':')[0]))]
    require(references == ['_balances[from]', '_balances[from]', '_balances[to]']
            and writes == ['_totalSupply += value', '_balances[from] = fromBalance - value',
                           '_totalSupply -= value', '_balances[to] += value']
            and not update['modifiers'], f'Changed ERC20 update write order or target: {references}, {writes}')
    debit_branch, credit_branch, log = update['body']['statements']
    debit = debit_branch['falseBody']['statements']
    credit = credit_branch['falseBody']['statements']
    require(source.text(debit_branch['condition']) == 'from == address(0)'
            and source.text(credit_branch['condition']) == 'to == address(0)'
            and [statement['nodeType'] for statement in debit] ==
                ['VariableDeclarationStatement', 'IfStatement', 'UncheckedBlock']
            and source.text(debit[0]) == 'uint256 fromBalance = _balances[from]'
            and source.text(debit[1]['condition']) == 'fromBalance < value'
            and len(credit) == 1 and credit[0]['nodeType'] == 'UncheckedBlock'
            and source.text(log) == 'emit Transfer(from, to, value)',
            'Changed ordinary ERC20 guards or unchecked write block')
    rescue = runpy.run_path(str(solidcore / 'inv64/CanonicalRescue/bind.py'))
    rescue_sources, rescue_ast = rescue['compile_sources'](solc)
    rescue['check_dispatch'](rescue_sources, rescue_ast)

    field = source.member('GenesisReputationToken', 'theoreticalSupply')
    artifact = output['contracts'][path]['GenesisReputationToken']
    require(artifact['evm']['methodIdentifiers'].get('transfer(address,uint256)') == 'a9059cbb',
            'Missing public Genesis transfer selector')
    runtime = artifact['evm']['deployedBytecode']
    code = runtime['object']
    refs = runtime['immutableReferences']
    require(re.fullmatch(r'(?:[0-9a-f]{2})+', code) and not runtime['linkReferences']
            and field['mutability'] == 'immutable' and set(refs) == {str(field['id'])},
            'Unexpected Genesis runtime template')
    cursor = 0
    pieces = []
    for ref in sorted(refs[str(field['id'])], key=lambda item: item['start']):
        offset = 2 * ref['start']
        require(ref['length'] == 32 and cursor <= offset
                and code[offset:offset + 64] == '0' * 64, 'Invalid Genesis immutable word site')
        pieces.extend([json.dumps(code[cursor:offset]), 'Inv59Installation.fixedHex 64 supply'])
        cursor = offset + 64
    require(pieces, 'No Genesis supply word was linked')
    pieces.append(json.dumps(code[cursor:]))
    (work / 'GenesisRuntime.lean').write_text(
        'import Installation\nnamespace Inv58.GenesisWithdrawal\n'
        'def compiledGenesis (supply : Nat) : String :=\n  '
        + ' ++\n  '.join(pieces) + '\nend Inv58.GenesisWithdrawal\n')
    print('PASS: inherited public REP transfer, ordered balance writes, and Genesis runtime template')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    args = parser.parse_args()
    lean, solc = (str(Path(tool).resolve()) if '/' in tool else tool for tool in (args.lean, args.solc))
    opening = runpy.run_path(str(HERE.parent / 'OpeningReads/replay.py'))
    config = opening['bind_sources'].__globals__
    config['BASELINE'] = BASELINE
    pin, require, run = opening['pin'], opening['require'], opening['run']
    require((opening['REPO'] / 'node_modules').is_dir(), 'Run bun install --frozen-lockfile first')
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    solc_version = run(solc, '--version')
    require(b'Version: 0.8.35+commit.47b9dedd' in solc_version and b'Emscripten' not in solc_version,
            'Expected native solc 0.8.35')
    pin(HERE.parent / 'OpeningReads/replay.py')
    with tempfile.TemporaryDirectory(prefix='inv58-genesis-') as directory:
        work = Path(directory)
        burn = opening['bind_sources'](work, solc)
        bind_genesis(opening, work, solc)
        env = dict(os.environ, LEAN_PATH=str(work))
        env.pop('LEAN_SRC_PATH', None)

        def compile_module(name):
            result = subprocess.run([lean, '-j1', '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                                    cwd=work, env=env, capture_output=True, text=True)
            require(result.returncode == 0 and not result.stderr, result.stdout + result.stderr)

        for name in ('Inv39CurrentSource', 'FactoryCatalogue', 'Inv64Source', 'WethRuntime'):
            compile_module(name)
        modules = {**opening['MODULES'], 'OpeningReads': 'inv58/OpeningReads/OpeningReads.lean'}
        for name, relative in modules.items():
            body = pin(opening['SOLIDCORE'] / relative).decode().replace('@BURN_ADDRESS@', str(burn))
            if name.startswith('Base'):
                body = re.sub(r'^import (Model|Source)$', r'import Base\1', body, flags=re.M)
            (work / f'{name}.lean').write_text(body)
            compile_module(name)
        compile_module('GenesisRuntime')
        roots = []
        for name in ('GenesisWithdrawal', 'GenesisExamples'):
            body = (HERE / f'{name}.lean').read_text()
            (work / f'{name}.lean').write_text(body)
            compile_module(name)
            namespace = 'Inv58.GenesisWithdrawal' + ('.Examples' if name == 'GenesisExamples' else '')
            roots.extend(f'{namespace}.{theorem}' for theorem in re.findall(r'^theorem (\w+)', body, re.M))
        (work / 'Audit.lean').write_text('import GenesisExamples\n' +
                                        ''.join(f'#print axioms {root}\n' for root in roots))
        reports = run(lean, '-DwarningAsError=true', 'Audit.lean', cwd=work, env=env, text=True)
        parsed = re.findall(r"^'([\w.]+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                            reports, re.M)
        require([name for name, _ in parsed] == roots and
                all(set(axioms.replace(',', '').split()) <= opening['AXIOMS'] for _, axioms in parsed),
                f'Unexpected Lean axiom reports:\n{reports}')
        print(reports, end='')
    print(f'PASS: INV-58 GenesisWithdrawal at {BASELINE}')


if __name__ == '__main__':
    main()
