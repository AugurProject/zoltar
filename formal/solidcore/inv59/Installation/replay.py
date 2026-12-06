#!/usr/bin/env python3
"""Replay the source-bound INV-59 installation and its EntryReads payout."""

import argparse
import json
from pathlib import Path
import re
import runpy
import shutil
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV59 = HERE.parent
INV58 = INV59.parent / 'inv58'
BASELINE = '20b89dd32a7ea763ceaf71ad7c4e92277aaf2b48'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INV59))
from replay import REPO, Source, compile_sources, nodes, project, require, run


def pin(path):
    relative = path.relative_to(REPO)
    require(PR3.matches(relative, run('git', 'show', f'{BASELINE}:{relative}'), path.read_bytes(), REPO),
            f'Changed reviewed input: {relative}')


def statements(source, node, expected):
    actual = [' '.join(source.text(item).removesuffix(';').split())
              for item in node['statements']]
    for statement in expected:
        require(statement in actual, f'Missing reviewed statement: {statement}')


def resolved(source, contract, function, target_contract, target_member):
    target = source.member(target_contract, target_member)['id']
    require(any(node.get('referencedDeclaration') == target
                for node in nodes(source.member(contract, function)['body'])),
            f'Unresolved {contract}.{function} reference to {target_contract}.{target_member}')


def check_installation(source):
    pool = 'SecurityPool'
    capital = 'SecurityPoolCapitalLedger'
    index = 'SecurityPoolCommitmentIndex'
    settlement = 'SecurityPoolSettlement'
    clones = 'SecurityPoolBoundClones'
    capital_deployer = f'{capital}Deployer'
    index_deployer = f'{index}Deployer'

    statements(source, source.member(pool, '')['body'], (
        'originUniverseId = origin.universeId',
        'zoltar = _factory.zoltar()',
        'collateralToken = origin.collateralToken',
        'deployers = deployment',
        'services = deployment.services.create(address(this))',
    ))
    setup = source.member(pool, 'prepareNext')['body']['statements'][2]
    stages = [
        ('SETUP_SETTLEMENT', (
            'settlement = deployers.settlement.create(address(this))',
            'settlement.initialize(deployers.books.create(address(settlement), minimumOutcomeRate), '
            'address(services), originUniverseId, CheckedCast.toUint48(block.timestamp))',
        )),
        ('SETUP_REPORTERS_AND_FORKS', ('forkController = deployers.forks.create(address(this), zoltar)',)),
        ('SETUP_CAPITAL', (
            'capitalImplementation = deployers.capital.createImplementation(zoltar, '
            'statoblastSecurityMultiplierBps, minimumCommitmentAttoEth, deployers.fees)',
            '_createCapital(originUniverseId)',
        )),
    ]
    for stage, expected in stages:
        require(source.text(setup['condition']) == f'setupStage == {stage}', f'Changed setup stage {stage}')
        statements(source, setup['trueBody'], expected)
        setup = setup['falseBody']
    # project() checks the full _createCapital body and registry writer census.
    source.body(pool, 'prepareForkChild', [
        'uint248 child = zoltar.getChildUniverseId(parent, outcome);',
        "require(address(capitalLedger[child]) == address(0), 'Child already prepared');",
        'if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome);',
        '_createCapital(child).beginForkImport();',
    ], ('onlyForkController',))
    source.body(pool, 'onlyForkController', [
        "require(msg.sender == forkController, 'Only fork coordinator');", '_',
    ])
    coordinator = 'SecurityPoolForkCoordinator'
    source.body(coordinator, 'prepareBranch', ['_freeze(parent);', 'return _prepare(parent, outcome);'],
                ('nonReentrant',))
    statements(source, source.member(coordinator, '_prepare')['body'], (
        'child = zoltar.getChildUniverseId(parent, outcome)',
        'securityPool.prepareForkChild(parent, outcome)',
    ))
    source.body('Zoltar', 'getChildUniverseId', ['return UniverseIds.child(universeId, outcomeIndex);'])
    source.body('UniverseIds', 'child', ['return uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex))));'])
    registry = source.member(pool, 'capitalLedger')
    require(registry['typeDescriptions']['typeString'] ==
            'mapping(uint248 => contract SecurityPoolCapitalLedger)' and registry['visibility'] == 'public',
            'Changed capital registry getter')

    source.body('SecurityPoolServicesDeployer', 'create', [
        'return SecurityPoolServices(payable(_deploy(abi.encode(authority))));',
    ])
    book = 'SecurityPoolSettlementBook'
    book_deployer = f'{book}Deployer'
    coordinator_deployer = f'{coordinator}Deployer'
    source.body(book_deployer, 'create', [
        'return SecurityPoolSettlementBook(_deploy(abi.encode(authority, minimumOutcomeRate, FEE_END_GRANULARITY)));',
    ])
    statements(source, source.member(book, '')['body'], (
        'securityPool = authority', 'writer = new SecurityPoolSettlementWriter()',
        'feeEndGranularity = endGranularity',
    ))
    source.body(coordinator_deployer, 'create', ['return _deploy(abi.encode(authority, zoltar));'])
    source.body(coordinator, '', [
        'securityPool = ISecurityPoolForkRoot(authority);',
        'zoltar = protocol;',
        'uint248 origin = securityPool.originUniverseId();',
        'originUniverseId = origin;',
        'clocks[origin].registered = true;',
    ])
    source.body('SecurityPoolServices', '', ['securityPool = authority;'])
    for deployer, target in (('SecurityPoolServicesDeployer', 'SecurityPoolServices'),
                             (capital_deployer, capital), (book_deployer, book),
                             (coordinator_deployer, coordinator)):
        source.body(deployer, '', [], ('CreationCodeDeployer',))
        base, = source.member(deployer, '')['modifiers']
        argument, = base['arguments']
        require(source.text(argument) == f'type({target}).creationCode'
                and any(node.get('referencedDeclaration') == source.contracts[target]['id']
                        for node in nodes(argument)),
                f'Changed creation code for {target}')
    code = 'CreationCodeDeployer'
    source.body(code, '', ['(firstCode, secondCode) = CreationCodeStorage.store(code);'])
    source.body(code, '_initCode', [
        'return abi.encodePacked(CreationCodeStorage.load(firstCode, secondCode), arguments);',
    ])
    source.body(code, '_deploy', ['return CreationCodeStorage.deploy(_initCode(arguments));'])
    storage = 'CreationCodeStorage'
    source.body(storage, 'deploy', [
        "assembly ('memory-safe') { deployed := create(0, add(initCode, 0x20), mload(initCode)) }",
        '_requireDeployed(deployed);',
    ])
    source.body(storage, '_requireDeployed', [
        'if (deployed != address(0)) return;',
        "assembly ('memory-safe') { let size := returndatasize() if gt(size, 0) { "
        "let data := mload(0x40) returndatacopy(data, 0, size) revert(data, size) } }",
        "revert('Contract deployment failed');",
    ])
    deployment = source.member(storage, 'deploy')
    require([node['name'] for node in deployment['returnParameters']['parameters']] == ['deployed'],
            'CREATE result must be the named return')
    for caller, function, target, member in (
        (pool, 'prepareNext', book_deployer, 'create'),
        (pool, 'prepareNext', 'ISecurityPoolForkCoordinatorDeployer', 'create'),
        (pool, 'prepareForkChild', 'Zoltar', 'getChildUniverseId'),
        (coordinator, '_prepare', 'ISecurityPoolForkRoot', 'prepareForkChild'),
        (book_deployer, 'create', code, '_deploy'),
        (coordinator_deployer, 'create', code, '_deploy'),
        (code, '_deploy', storage, 'deploy'),
        (clones, 'create', storage, 'deploy'),
        (storage, 'deploy', storage, '_requireDeployed'),
    ):
        resolved(source, caller, function, target, member)
    statements(source, source.member(settlement, '')['body'], (
        'securityPool = authority', 'collateralToken = token',
    ))
    source.body(settlement, 'initialize', [
        "require(msg.sender == securityPool, 'Only security pool');",
        "require(address(ledger) == address(0) && address(book) != address(0) && serviceAuthority != address(0), 'Settlement ledger initialized');",
        'ledger = book;',
        'services = serviceAuthority;',
        'universes[originUniverseId].bookId = book.createBook(timestamp);',
    ])
    source.body(capital_deployer, 'createImplementation', [
        'return SecurityPoolCapitalLedger(_deploy(abi.encode(msg.sender, zoltar, multiplier, '
        'minimumCommitment, lifecycleDelegate, modules.repairAuctionDelegate())));',
    ])
    source.body(capital_deployer, 'create', [
        "require(implementation.securityPool() == msg.sender, 'Only capital security pool');",
        'address rep = address(implementation.zoltar().getRepToken(universeId));',
        "require(rep != address(0), 'Capital REP unavailable');",
        'capital = SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(universeId, rep)));',
    ])
    source.body(index_deployer, 'create', [
        'index = SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(authority)));',
        'index.initialize();',
    ])
    for contract, field, target in (
        (capital_deployer, 'lifecycleDelegate', 'SecurityPoolCapitalLifecycleDelegate'),
        (index_deployer, 'implementation', index),
    ):
        declaration = source.member(contract, field)
        require(declaration['mutability'] == 'immutable'
                and declaration['value']['expression']['typeName']['pathNode']['referencedDeclaration']
                == source.contracts[target]['id'],
                f'Changed immutable creation of {target}')
    source.body(index, 'initialize', [
        "require(msg.sender == initializer, 'Only commitment deployer');",
        "require(capitalLedger() != address(0), 'Invalid commitment authority');",
        'nextBatch = 1;',
    ])
    statements(source, source.member(capital, '')['body'], (
        'securityPool = authority', 'lifecycleDelegate = lifecycle',
    ))
    statements(source, source.member(capital, 'initialize')['body'], (
        "require(msg.sender == securityPool, 'Only security pool')",
        'forkAuthority = coordinator',
    ))
    source.body(clones, 'create', ['return CreationCodeStorage.deploy(initCode(implementation, bindings));'])
    source.body(clones, 'initCode', [
        "bytes memory runtime = abi.encodePacked(hex'363d3d373d3d3d363d73', implementation, hex'5af43d82803e903d91602b57fd5bf3', bindings);",
        "return abi.encodePacked(hex'3d61', uint16(runtime.length), hex'80600b3d3981f3', runtime);",
    ])
    require(source.member(clones, 'FORWARDER_LENGTH')['value']['value'] == '45', 'Changed clone prefix')
    source.body(clones, 'boundAddress', [
        'uint256 offset = FORWARDER_LENGTH;',
        "require(address(this).code.length == offset + 20, 'Capital module requires a clone');",
        "assembly ('memory-safe') { extcodecopy(address(), 0, offset, 20) binding := shr(96, mload(0)) }",
    ])
    source.body(clones, 'universeBindings', [
        'uint256 offset = FORWARDER_LENGTH;',
        "require(address(this).code.length == offset + 51, 'Universe module requires a clone');",
        "assembly ('memory-safe') { let ptr := mload(0x40) extcodecopy(address(), ptr, offset, 51) "
        "universe := shr(8, mload(ptr)) token := shr(96, mload(add(ptr, 31))) }",
    ])
    module = 'SecurityPoolCapitalModule'
    source.body(module, 'capitalLedger', ['return SecurityPoolBoundClones.boundAddress();'])
    source.body(module, 'onlyCapitalLedger', [
        "require(msg.sender == capitalLedger(), 'Only capital ledger');", '_',
    ])
    require('onlyCapitalLedger' in [source.text(item['modifierName'])
                                   for item in source.member(index, 'claim')['modifiers']],
            'Index claim lost its ledger authorization')
    source.body('SecurityPoolCapitalState', 'universeId', [
        '(universe, ) = SecurityPoolBoundClones.universeBindings();',
    ])
    source.body('SecurityPoolCapitalState', 'repToken', [
        '(, address token) = SecurityPoolBoundClones.universeBindings();',
        'return IERC20(token);',
    ])
    source.body('DelegateCall', 'invoke', [
        'bool success;', '(success, returnData) = target.delegatecall(callData);',
        'if (!success) bubbleRevert(returnData);',
    ])


def compile_projection(solc, sources, settings):
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': value} for path, value in sources.items()},
        'settings': settings,
    }
    output = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return output


def check_cached_return(solc, sources):
    storage = 'contracts/statoblast/CreationCodeStorage.sol'
    coordinator = 'contracts/statoblast/SecurityPoolForkCoordinator.sol'
    statement = '_requireDeployed(deployed);'
    final_create = sources[storage].replace(
        statement, statement + '\n\t\treturn address(1);', 1)
    coordinator_create = sources[coordinator].replace(
        'contract SecurityPoolForkCoordinatorDeployer is CreationCodeDeployer {',
        'contract SecurityPoolForkCoordinatorDeployer is CreationCodeDeployer { address private cached;',
    ).replace('return _deploy(abi.encode(authority, zoltar));',
              '_deploy(abi.encode(authority, zoltar)); return cached;')
    for path, mutated, member in (
        (storage, final_create, 'CreationCodeStorage.deploy'),
        (coordinator, coordinator_create, 'SecurityPoolForkCoordinatorDeployer.create'),
    ):
        require(mutated != sources[path], f'No mutation applied to {member}')
        changed = {**sources, path: mutated}
        output = compile_projection(solc, changed, {'outputSelection': {
            '*': {'': ['ast']}, path: {'*': ['evm.methodIdentifiers']},
        }})
        try:
            check_installation(Source(changed, output))
        except SystemExit as error:
            require(str(error).startswith(f'Unexpected body for {member}:'),
                    f'Wrong rejection for replacement return: {error}')
        else:
            require(False, f'Replacement return passed installation projection for {member}')
        print(f'PASS: replacement return rejected for {member} with source pins bypassed')


def compiled_weth(solc, sources):
    path = 'contracts/statoblast/WETH9.sol'
    settings = json.loads(run('bun', '-e', """
import {mainCompilerSettings} from './solidity/ts/compile.ts'
console.log(JSON.stringify(mainCompilerSettings))
"""))
    settings['outputSelection'] = {path: {'WETH9': [
        'evm.deployedBytecode.object', 'evm.deployedBytecode.immutableReferences',
        'evm.deployedBytecode.linkReferences',
    ]}}
    output = compile_projection(solc, {path: sources[path]}, settings)
    runtime = output['contracts'][path]['WETH9']['evm']['deployedBytecode']
    code = runtime['object']
    require(re.fullmatch(r'(?:[0-9a-f]{2})+', code) and not runtime['immutableReferences']
            and not runtime['linkReferences'], 'Expected complete compiled WETH deployed bytecode')
    digest = run('bun', '-e', """
import {keccak256} from '@zoltar/core-shared/evm/ethereum'
console.log(keccak256(await Bun.stdin.text()))
""", input=f'0x{code}'.encode()).decode().strip()
    require(digest == '0x664399615dc3e489416583855e1125048c92043bc544f20dc1de8f1a78106b20',
            'Compiled WETH runtime differs from the baseline deployment hash')
    print(f'PASS: exact WETH runtime ({len(code) // 2} bytes, Keccak-256 {digest})')
    return code


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = (shutil.which(arg) for arg in (args.solc, args.lean))
    require(solc and lean, 'Supply native solc 0.8.35 and Lean 4.36.0')
    solc, lean = (str(Path(tool).resolve()) for tool in (solc, lean))
    require(run(lean, '--version').startswith(b'Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    require(b'Emscripten' not in run(solc, '--version'), 'Expected native solc')
    require(not run('git', 'diff', '--name-only', BASELINE, '--', 'solidity/contracts',
                    'solidity/ts/compile.ts', 'bun.lock'), 'Compiler inputs differ from the baseline')

    service = INV59 / 'ServiceWrites'
    delivery = INV59 / 'CanonicalDelivery'
    reads = INV59 / 'EntryReads'
    canonical = INV58 / 'CanonicalWithdrawal'
    dependencies = [INV59 / 'replay.py', INV59 / 'Payout/replay.py', service / 'replay.py',
                    delivery / 'replay.py', reads / 'replay.py', canonical / 'replay.py',
                    INV58 / 'Withdrawal/replay.py', REPO / 'tooling/contracts/uniswap-deployment.mts']
    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((INV59, 'Base'), (INV59 / 'Payout', ''))
        for module in ('Model', 'Source', 'Proof')
    }
    modules.update({
        'ServiceWrites': service / 'ServiceWrites.lean',
        'Inv58': INV58 / 'Inv58.lean',
        'Accounting': INV58 / 'Withdrawal/Accounting.lean',
        'Canonical': canonical / 'Canonical.lean',
        'Delivery': delivery / 'Delivery.lean',
        'EntryReads': reads / 'EntryReads.lean',
    })
    for path in [*dependencies, *modules.values()]:
        pin(path)

    sources, output = compile_sources(solc)
    source = Source(sources, output)
    burn = project(source)
    check_installation(source)
    check_cached_return(solc, sources)
    weth_runtime = compiled_weth(solc, sources)
    runpy.run_path(str(reads / 'replay.py'))['check_entries'](source)
    runpy.run_path(str(INV59 / 'Payout/replay.py'))['check_owner'](source)
    delivery_checks = runpy.run_path(str(delivery / 'replay.py'))
    delivery_checks['check_balance_calls'](source)
    delivery_checks['check_installation_edges'](source)
    weth = runpy.run_path(str(canonical / 'replay.py'))
    weth['check_weth'](weth['withdrawal_dependency'](), solc)
    print('PASS: typed installation and payout source projection')

    compiler = runpy.run_path(str(service / 'replay.py'))['compile_module']
    with TemporaryDirectory(prefix='inv59-installation-') as directory:
        work = Path(directory)
        local = ('Installation', 'Examples')
        (work / 'WethRuntime.lean').write_text(
            'namespace Inv59Installation\n'
            '-- Exact lowercase hex, without 0x, from the pinned main compiler profile.\n'
            f'def compiledWeth : String := "{weth_runtime}"\n'
            'end Inv59Installation\n')
        for module, path in {**modules, **{m: HERE / f'{m}.lean' for m in local}}.items():
            content = path.read_text().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            if module in (*local, 'EntryReads'):
                roots = re.findall(r'^#print axioms ([\w.]+)$', content, re.MULTILINE)
                declarations = re.findall(r'^(?:private )?theorem (\w+)', content, re.MULTILINE)
                require(sorted(declarations) == sorted(roots), f'Unaudited declarations in {module}')
            (work / f'{module}.lean').write_text(content)
        count = sum(compiler(work, lean, module) for module in (*modules, 'WethRuntime', *local))
    print(f'PASS: INV-59 installation with {count} axiom reports at {BASELINE}')


if __name__ == '__main__':
    main()
