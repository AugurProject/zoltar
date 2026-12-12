"""Replay the source-bound Genesis supply and public withdrawal application."""

import argparse
from collections import Counter
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile
from urllib.request import Request, urlopen

HERE = Path(__file__).resolve().parent
BASELINE = 'e7bc73a447afe4be33589ea130c8313536ff07eb'
PREVIOUS = HERE.parent / 'GenesisWithdrawal'
TOKEN = 'contracts/GenesisReputationToken.sol'
FIXTURE = 'GenesisFixture.sol'
REGISTRY = 'contracts/Zoltar.sol'


def bind_writers(opening, work, solc):
    run, require, pin = (opening[k] for k in ('run', 'require', 'pin'))
    repo = opening['REPO']
    for path in (TOKEN, 'contracts/ERC20.sol', 'contracts/IERC20.sol', 'contracts/Constants.sol', REGISTRY):
        pin(repo / 'solidity' / path)
    inv59 = runpy.run_path(str(opening['SOLIDCORE'] / 'inv59/replay.py'))
    nodes = inv59['nodes']
    inputs = json.loads(run('bun', '-e', '''
import {mainCompilerSettings, loadContractSources, createMainCompilerSources} from './solidity/ts/compile.ts'
console.log(JSON.stringify({settings: mainCompilerSettings,
  sources: Object.fromEntries(createMainCompilerSources(await loadContractSources()))}))
'''))
    sources = inputs['sources']
    sources[FIXTURE] = (HERE / FIXTURE).read_text()
    inputs['settings']['outputSelection'] = {
        '*': {'': ['ast']},
        TOKEN: {'GenesisReputationToken': ['evm.deployedBytecode', 'evm.methodIdentifiers']},
        REGISTRY: {'Zoltar': ['evm.methodIdentifiers']},
        FIXTURE: {'GenesisFixture': ['evm.bytecode', 'evm.methodIdentifiers']},
    }
    request = {'language': 'Solidity', 'settings': inputs['settings'],
               'sources': {name: {'content': body} for name, body in sources.items()}}
    result = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    source = inv59['Source'](sources, result)
    token = source.contracts['GenesisReputationToken']
    erc20 = source.contracts['ERC20']
    interface, = (item for item in result['sources']['contracts/IERC20.sol']['ast']['nodes']
                  if item['nodeType'] == 'ContractDefinition')
    require(token['linearizedBaseContracts'] == [token['id'], erc20['id'], interface['id']],
            'Changed Genesis lineage')
    functions = {item['id']: item for contract in (token, erc20) for item in contract['nodes']
                 if item['nodeType'] == 'FunctionDefinition'}
    constructors = [item for item in functions.values() if item['kind'] == 'constructor']
    genesis, base = constructors
    require([p['name'] for p in genesis['parameters']['parameters']] ==
            ['initialHolders', 'initialBalances'], 'Changed constructor inputs')
    statements = genesis['body']['statements']
    require([item['nodeType'] for item in statements] == [
        'ExpressionStatement', 'ExpressionStatement', 'VariableDeclarationStatement',
        'ForStatement', 'ExpressionStatement',
    ] and source.text(statements[-1]).removesuffix(';') == 'theoreticalSupply = supply', 'Changed constructor loop')
    fields = {source.member(contract, name)['id']: name for contract, name in (
        ('ERC20', '_balances'), ('ERC20', '_totalSupply'), ('ERC20', '_allowances'),
        ('GenesisReputationToken', 'theoreticalSupply'),
    )}

    def writes(item):
        found = Counter()
        for node in nodes(item['body']):
            if node['nodeType'] != 'Assignment':
                continue
            lhs = node['leftHandSide']
            while lhs['nodeType'] == 'IndexAccess':
                lhs = lhs['baseExpression']
            field = fields.get(lhs.get('referencedDeclaration'))
            if field:
                found[source.text(node)] += 1
        return found

    def callees(item):
        return {node['expression'].get('referencedDeclaration') for node in nodes(item['body'])
                if node['nodeType'] == 'FunctionCall'} & functions.keys()

    mint = source.member('ERC20', '_mint')['id']
    update = source.member('ERC20', '_update')['id']
    transfer = source.member('ERC20', '_transfer')['id']
    spend = source.member('ERC20', '_spendAllowance')['id']
    allowance = source.member('ERC20', 'allowance')['id']
    approve_wrapper, approve_impl = sorted(
        (item['id'] for item in functions.values() if item['name'] == '_approve'),
        key=lambda key: len(functions[key]['parameters']['parameters']),
    )
    require(genesis['modifiers'][0]['modifierName']['referencedDeclaration'] == erc20['id']
            and not base['modifiers'], 'Changed base constructor')
    expected_edges = {
        genesis['id']: {mint}, mint: {update}, transfer: {update},
        spend: {allowance, approve_impl}, approve_wrapper: {approve_impl},
        source.member('ERC20', 'transfer')['id']: {transfer},
        source.member('ERC20', 'transferFrom')['id']: {spend, transfer},
        source.member('ERC20', 'approve')['id']: {approve_wrapper},
        source.member('ERC20', '_burn')['id']: {update},
    }
    expected_writes = {
        genesis['id']: Counter(['theoreticalSupply = supply']),
        update: Counter(['_totalSupply += value', '_totalSupply -= value',
                         '_balances[from] = fromBalance - value', '_balances[to] += value']),
        approve_impl: Counter(['_allowances[owner][spender] = value']),
    }
    for key, item in functions.items():
        require(callees(item) == expected_edges.get(key, set()), f'Unexpected call edges in {item["name"]}')
        require(writes(item) == expected_writes.get(key, Counter()), f'Unexpected writes in {item["name"]}')
        require(not item['modifiers'] or key == genesis['id'], f'Unexpected modifiers in {item["name"]}')
    artifact = result['contracts'][TOKEN]['GenesisReputationToken']['evm']
    require(set(artifact['methodIdentifiers']) == {
        'transfer(address,uint256)', 'transferFrom(address,address,uint256)', 'approve(address,uint256)',
        'balanceOf(address)', 'allowance(address,address)', 'totalSupply()', 'getTotalTheoreticalSupply()',
        'name()', 'symbol()', 'decimals()',
    }, 'Changed Genesis public surface')
    source.body('Zoltar', 'getRepToken', ['return universes[universeId].reputationToken'])
    registry = source.member('Zoltar', 'universes')['id']
    registry_constructor, = (item for item in source.contracts['Zoltar']['nodes']
                             if item.get('kind') == 'constructor')
    assignments = [node for node in nodes(registry_constructor['body'])
                   if node['nodeType'] == 'Assignment'
                   and node['leftHandSide']['nodeType'] == 'IndexAccess'
                   and node['leftHandSide']['baseExpression'].get('referencedDeclaration') == registry]
    require(len(assignments) == 1
            and source.text(assignments[0]['leftHandSide']) == 'universes[0]'
            and 'reputationToken: ReputationToken(address(_genesisReputationToken))' in
            source.text(assignments[0]['rightHandSide']), 'Changed initial genesis registry binding')
    cap = source.text(source.member('Constants', 'MAX_ATTO_REP')['value'])
    require(cap == '11_000_000e18', 'Changed Genesis mint cap')
    (work / 'GenesisConstants.lean').write_text(
        'namespace Inv58.GenesisSupply\ndef genesisCap : Nat := 11000000000000000000000000\n'
        'end Inv58.GenesisSupply\n')
    print('PASS: pinned constructor, declaration-resolved writer and call census, and public ABI')
    return result['contracts'], next(iter(artifact['deployedBytecode']['immutableReferences'].values()))


def check_fixture(opening, anvil, contracts, immutables):
    require = opening['require']
    fixture = contracts[FIXTURE]['GenesisFixture']['evm']
    token = contracts[TOKEN]['GenesisReputationToken']['evm']
    registry = contracts[REGISTRY]['Zoltar']['evm']
    with subprocess.Popen([anvil, '--port', '0', '--hardfork', 'osaka', '--no-mining'],
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as server:
        try:
            for line in server.stdout:
                if match := re.search(r'Listening on ([\d.:]+)', line):
                    endpoint = 'http://' + match[1]
                    break
            else:
                raise SystemExit('Anvil exited before opening RPC')

            def rpc(method, *params):
                body = json.dumps(dict(jsonrpc='2.0', id=1, method=method, params=params)).encode()
                with urlopen(Request(endpoint, body, {'Content-Type': 'application/json'}), timeout=15) as response:
                    output = json.load(response)
                require('error' not in output, f'{method}: {output}')
                return output['result']

            def call(address, artifact, signature, *args):
                data = artifact['methodIdentifiers'][signature] + ''.join(f'{arg:064x}' for arg in args)
                return int(rpc('eth_call', dict(to=address, data='0x' + data), 'latest'), 16)

            sender = rpc('eth_accounts')[0]
            transaction = rpc('eth_sendTransaction', dict(
                **{'from': sender}, gas=hex(25_000_000), data='0x' + fixture['bytecode']['object']))
            rpc('evm_mine')
            receipt = rpc('eth_getTransactionReceipt', transaction)
            require(receipt and receipt['status'] == '0x1', f'Fixture deployment failed: {receipt}')
            address = receipt['contractAddress']
            observed_token = call(address, fixture, 'token()')
            token_address = f'0x{observed_token:040x}'
            zoltar = f'0x{call(address, fixture, "zoltar()"):040x}'
            registered = call(zoltar, registry, 'getRepToken(uint248)', 0)
            supply = call(token_address, token, 'totalSupply()')
            theoretical = call(token_address, token, 'getTotalTheoreticalSupply()')
            expected = token['deployedBytecode']['object']
            for slot in immutables:
                offset = 2 * slot['start']
                expected = expected[:offset] + f'{theoretical:064x}' + expected[offset + 64:]
            require(rpc('eth_getCode', token_address, 'latest') == '0x' + expected
                    and registered == observed_token and theoretical == supply == 100
                    and call(token_address, token, 'balanceOf(address)', int(address, 16)) == 80
                    and call(token_address, token, 'balanceOf(address)', 2) == 20,
                    'Deployed runtime, registry, or endpoint reads differ from the fixture')
        finally:
            server.terminate()
    print('PASS: deployed repository token and Zoltar fixture, reads, and immutable runtime substitution')


def check_lean(opening, work, lean, burn):
    run, require, pin = (opening[k] for k in ('run', 'require', 'pin'))
    env = dict(os.environ, LEAN_PATH=str(work))
    env.pop('LEAN_SRC_PATH', None)

    def compile_module(name):
        run(lean, '-j1', '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean', cwd=work, env=env)

    for name in ('Inv39CurrentSource', 'FactoryCatalogue', 'Inv64Source', 'WethRuntime'):
        compile_module(name)
    modules = {**opening['MODULES'], 'OpeningReads': 'inv58/OpeningReads/OpeningReads.lean',
               'GenesisWithdrawal': 'inv58/GenesisWithdrawal/GenesisWithdrawal.lean'}
    for name, relative in modules.items():
        if name == 'GenesisWithdrawal':
            compile_module('GenesisRuntime')
        body = pin(opening['SOLIDCORE'] / relative).decode().replace('@BURN_ADDRESS@', str(burn))
        if name.startswith('Base'):
            body = re.sub(r'^import (Model|Source)$', r'import Base\1', body, flags=re.M)
        (work / f'{name}.lean').write_text(body)
        compile_module(name)
    (work / 'BalanceCensus.lean').write_bytes((opening['SOLIDCORE'] / 'shared/BalanceCensus.lean').read_bytes())
    compile_module('BalanceCensus')
    compile_module('GenesisConstants')
    roots = []
    for name in ('GenesisSupply', 'WithdrawalApplication', 'Examples'):
        body = (HERE / f'{name}.lean').read_text()
        (work / f'{name}.lean').write_text(body)
        compile_module(name)
        namespace = 'Inv58.GenesisSupply' + ('.Examples' if name == 'Examples' else '')
        roots.extend(f'{namespace}.{theorem}' for theorem in re.findall(r'^theorem (\w+)', body, re.M))
    (work / 'Audit.lean').write_text('import Examples\n' +
                                    ''.join(f'#print axioms {root}\n' for root in roots))
    reports = run(lean, '-DwarningAsError=true', 'Audit.lean', cwd=work, env=env, text=True)
    parsed = re.findall(r"^'([\w.]+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
                        reports, re.M)
    require([name for name, _ in parsed] == roots and
            all(set(axioms.replace(',', '').split()) <= opening['AXIOMS'] for _, axioms in parsed),
            f'Unexpected Lean axiom reports:\n{reports}')
    print(reports, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--anvil', default='node_modules/.bin/anvil')
    args = parser.parse_args()
    lean, solc, anvil = (str(Path(tool).resolve()) if '/' in tool else tool
                         for tool in (args.lean, args.solc, args.anvil))
    opening = runpy.run_path(str(HERE.parent / 'OpeningReads/replay.py'))
    opening['bind_sources'].__globals__['BASELINE'] = BASELINE
    run, require, pin = (opening[k] for k in ('run', 'require', 'pin'))
    require((opening['REPO'] / 'node_modules').is_dir(), 'Run bun install --frozen-lockfile first')
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    solc_version = run(solc, '--version')
    require(b'Version: 0.8.35+commit.47b9dedd' in solc_version and b'Emscripten' not in solc_version,
            'Expected native solc 0.8.35')
    pin(HERE.parent / 'OpeningReads/replay.py')
    pin(PREVIOUS / 'replay.py')
    previous = runpy.run_path(str(PREVIOUS / 'replay.py'))
    with tempfile.TemporaryDirectory(prefix='inv58-genesis-supply-') as directory:
        work = Path(directory)
        burn = opening['bind_sources'](work, solc)
        previous['bind_genesis'](opening, work, solc)
        contracts, immutables = bind_writers(opening, work, solc)
        check_lean(opening, work, lean, burn)
        check_fixture(opening, anvil, contracts, immutables)
    print(f'PASS: INV-58 GenesisSupply at {BASELINE}')


if __name__ == '__main__':
    main()
