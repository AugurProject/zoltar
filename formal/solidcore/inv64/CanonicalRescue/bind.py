"""Pin the source tree, type-check it, and verify canonical REP dispatch."""

import hashlib
import importlib.util
import json
import subprocess
import sys
from pathlib import Path
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
ROOT = REPO / 'solidity'
spec = importlib.util.spec_from_file_location('inv64_binding', HERE.parent / 'bind-source.py')
inv64 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(inv64)
require = inv64.require


def compile_sources(compiler):
    digest = hashlib.sha256()
    sources = {}
    paths = sorted((ROOT / 'contracts').rglob('*.sol'))
    paths += [HERE.parent / name for name in ('Inv64.lean', 'bind-source.py')]
    for path in paths:
        # The digest pins the exact bytes of the Solidity tree and of the parent proof
        # inputs, which main does not carry, as checked against main by the parent binder.
        raw = pinned = path.read_bytes()
        digest.update(path.relative_to(REPO).as_posix().encode() + b'\0')
        digest.update(hashlib.sha256(pinned).digest())
        if path.is_relative_to(ROOT):
            key = path.relative_to(ROOT).as_posix()
            content = raw.decode().replace('\r\n', '\n')
            # The main compiler profile compiles OpenOracle's exact 0.8.28 pragma and the
            # imported WETH9/Multicall3 0.8.35 pragmas as 0.8.39.
            if key.startswith(inv64.ORACLE):
                content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;')
            if key in ('contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol'):
                content = content.replace('pragma solidity 0.8.35;', 'pragma solidity 0.8.39;')
            sources[key] = content
            if key.startswith(inv64.VENDOR):
                sources['@openzeppelin/contracts/' + key.removeprefix(inv64.VENDOR)] = content
    require(digest.hexdigest() == (HERE / 'baseline.sha256').read_text().strip(),
            f'INV64 proof inputs differ from {BASELINE}')
    version = subprocess.check_output([compiler, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, version)
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': value} for key, value in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output(
        [compiler, '--standard-json'], input=json.dumps(request), text=True
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources, output['sources']


def check_dispatch(sources, compiled):
    files = {entry['id']: key for key, entry in compiled.items()}
    contracts = {
        node['id']: node
        for key, entry in compiled.items()
        if key.startswith('contracts/') and '/openOracle/' not in key
        for node in entry['ast']['nodes']
        if node['nodeType'] == 'ContractDefinition'
    }
    named = {node['name']: node for node in contracts.values()}

    def functions(contract, name):
        return [node for node in contract['nodes']
                if node['nodeType'] == 'FunctionDefinition' and node['name'] == name]

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        source = sources[files[file_id]].encode()
        return ' '.join(source[start:start + length].decode().split())

    def clauses(contract, method, *expected):
        (method,) = functions(named[contract], method)
        body = fragment(method['body'])
        for excerpt in expected:
            _, found, body = body.partition(excerpt)
            require(found, f'{contract}.{method["name"]} lacks {excerpt}')
        return method

    erc20 = named['ERC20']
    for name in ('ReputationToken', 'GenesisReputationToken'):
        lineage = named[name]['linearizedBaseContracts']
        for method in ('transferFrom', '_spendAllowance', 'allowance', '_approve',
                       '_transfer', '_update', 'balanceOf', 'totalSupply'):
            implementations = [base for base in map(contracts.__getitem__, lineage)
                               if functions(base, method) and base['contractKind'] != 'interface']
            require(implementations == [erc20], f'{name}.{method} changed dispatch')
    clauses('ERC20', 'transferFrom', 'address spender = msg.sender;',
            '_spendAllowance(from, spender, value);', '_transfer(from, to, value);', 'return true;')
    clauses('ERC20', 'allowance', 'return _allowances[owner][spender];')
    clauses('ERC20', 'balanceOf', 'return _balances[account];')
    clauses('ERC20', 'totalSupply', 'return _totalSupply;')
    clauses('ERC20', '_spendAllowance', 'currentAllowance = allowance(owner, spender);',
            'currentAllowance < type(uint256).max', 'currentAllowance < value',
            '_approve(owner, spender, currentAllowance - value, false);')
    clauses('ERC20', '_transfer', 'from == address(0)', 'to == address(0)', '_update(from, to, value);')
    clauses('ERC20', '_update', 'fromBalance = _balances[from];', 'fromBalance < value',
            '_balances[from] = fromBalance - value;', '_balances[to] += value;', 'emit Transfer(')
    approve = [node for node in functions(erc20, '_approve')
               if len(node['parameters']['parameters']) == 4]
    (approve,) = approve
    require('if (owner == address(0))' in fragment(approve['body'])
            and 'if (spender == address(0))' in fragment(approve['body'])
            and '_allowances[owner][spender] = value;' in fragment(approve['body']),
            'Unexpected allowance write')

    clauses('ReputationToken', '', "_zoltar != address(0)", 'zoltar = _zoltar;')
    clauses('ReputationToken', 'initialize', 'universeId = universeId_;',
            'totalTheoreticalSupplyAttoRep = totalTheoreticalSupplyAttoRep_;')
    clauses('GenesisReputationToken', '', '_mint(holder, balance);',
            'supply <= Constants.MAX_ATTO_REP', 'theoreticalSupply = supply;')
    clauses('GenesisReputationToken', 'getTotalTheoreticalSupply', 'return theoreticalSupply;')
    clauses('Zoltar', '', 'address(_genesisReputationToken).code.length != 0',
            'genesisReputationToken = _genesisReputationToken;',
            'universes[0] = Universe(', 'reputationToken: ReputationToken(address(_genesisReputationToken))',
            '_genesisReputationToken.getTotalTheoreticalSupply()', 'genesisSupply != 0',
            'genesisSupply <= Constants.MAX_ATTO_REP')
    deploy = clauses('Zoltar', 'ensureChild', 'if (address(universes[childUniverseId].reputationToken) != address(0)) return childUniverseId;',
                     'new ReputationToken{salt: bytes32(uint256(childUniverseId))}(address(this));',
                     'childReputationToken.initialize(childUniverseId, childUniverseTheoreticalSupplyAttoRep, repNumber);',
                     'universes[childUniverseId] = Universe(', 'reputationToken: childReputationToken')
    declaration, = (stmt for stmt in deploy['body']['statements']
                    if any(item['name'] == 'childReputationToken'
                           for item in stmt.get('declarations', []) if item))
    token_type = declaration['initialValue']['expression']['expression']['typeName']
    require(token_type['pathNode']['referencedDeclaration'] == named['ReputationToken']['id'],
            'Child creation resolves to a different REP contract')
    clauses('Zoltar', 'getRepToken', 'return universes[universeId].reputationToken;')
    clauses('SecurityPool', '', 'zoltar = _factory.zoltar();')
    # Main binds the ledger clone's universe, REP, pool and Zoltar as words 0-3 of its code.
    clauses('SecurityPool', '_createCapital', 'address rep = address(zoltar.getRepToken(universeId));',
            'SecurityPoolBoundClones.create(capitalImplementation, abi.encode(universeId, rep, address(this), zoltar,')
    clauses('SecurityPoolCapitalState', 'universeId', 'SecurityPoolBoundClones.word(0, CAPITAL_BINDING_WORDS)')
    clauses('SecurityPoolCapitalState', 'repToken', 'SecurityPoolBoundClones.boundAddress(1, CAPITAL_BINDING_WORDS)')
    clauses('SecurityPoolCapitalLedger', 'securityPool', 'SecurityPoolBoundClones.boundAddress(2, CAPITAL_BINDING_WORDS)')
    clauses('SecurityPoolCapitalLedger', 'zoltar', 'SecurityPoolBoundClones.boundAddress(3, CAPITAL_BINDING_WORDS)')
    clauses('SecurityPoolBoundClones', 'initCode', 'implementation', ', bindings)')
    clauses('SecurityPoolBoundClones', 'word',
            "require(index < count && address(this).code.length == FORWARDER_LENGTH + count * 32, 'Module requires a clone');",
            'extcodecopy(address(), 0, add(FORWARDER_LENGTH, mul(index, 32)), 32)')
    clauses('SafeERC20Ops', '_callOptionalReturn', 'address(token).code.length > 0',
            'address(token).call(callData);', 'require(success,', 'abi.decode(returnData, (bool))')


if __name__ == '__main__':
    source_text, compiled_ast = compile_sources(sys.argv[1])
    check_dispatch(source_text, compiled_ast)
    require(inv64.BASELINE == BASELINE, f'Parent INV-64 binder is pinned to {inv64.BASELINE}')
    inv64.bind(source_text, compiled_ast)
