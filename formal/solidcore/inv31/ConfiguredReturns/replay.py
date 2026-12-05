"""Bind the operation return-data census to WETH pools under all four manifests."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import runpy
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
INV31 = HERE.parent
ROOT = INV31.parents[2]
BASE = '1953a9efe6a2547d7e6dd95213ffd2f0dda9f6ae'
MODULES = ['securityPoolCapitalLedgerDeployer', 'securityPoolCommitmentIndexDeployer',
           'securityPoolCapitalFeeStreamsDeployer', 'securityPoolSettlementBookDeployer',
           'securityPoolSettlementDeployer', 'securityPoolReporterLedgerDeployer',
           'securityPoolForkCoordinatorDeployer', 'securityPoolServicesDeployer',
           'securityPoolRepairAuctionDeployer']


def keccak(data):
    return subprocess.check_output(['bun', '-e',
        "import { keccak256 } from '@zoltar/core-shared/evm/ethereum'; console.log(keccak256(process.argv[1]))",
        '0x' + data.hex()], cwd=ROOT, text=True).strip()


def creation_hash(solc):
    js = """import {loadContractSources, createMainCompilerSources, mainCompilerSettings}
    from './solidity/ts/compile.ts'
    console.log(JSON.stringify({sources:Object.fromEntries(createMainCompilerSources(
      await loadContractSources())),settings:mainCompilerSettings}))"""
    config = json.loads(subprocess.check_output(['bun', '-e', js], cwd=ROOT))
    file = 'contracts/statoblast/SecurityPool.sol'
    config['settings']['outputSelection'] = {file: {'SecurityPool': ['evm.bytecode.object']}}
    request = {'language': 'Solidity', 'settings': config['settings'],
               'sources': {k: {'content': v} for k, v in config['sources'].items()}}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request).encode()))
    bytecode = result['contracts'][file]['SecurityPool']['evm']['bytecode']['object']
    return keccak(bytes.fromhex(bytecode))


def verify_manifests(records, expected_pool):
    old = runpy.run_path(str(INV31.parent / 'inv58/IndependentRetry/replay.py'))
    ident = runpy.run_path(str(INV31.parent / 'inv64/check-genesis-rep.py'))
    address = old['WETH']
    # The verified record contains source and complete runtime. The published
    # Sepolia creation artifact contains its actual returned runtime.
    if records:
        main = json.loads((records / (address + '.source')).read_bytes())
    else:
        main = ident['fetch']('https://eth.blockscout.com/api/v2/smart-contracts/' + address.lower())
    assert main['name'] == 'WETH9' and main['is_verified'] and not main['is_changed_bytecode']
    assert main['proxy_type'] is None and not main['implementations']
    runtime = bytes.fromhex(main['deployed_bytecode'][2:])
    assert (hashlib.sha256(main['source_code'].encode()).hexdigest(),
            hashlib.sha256(runtime).hexdigest()) == old['WETH_PINS']
    assert 'public balanceOf;' in ' '.join(main['source_code'].split())
    published = json.loads((ROOT / 'scripts/artifacts/uniswap-deployment.json').read_bytes())['sepoliaPublished']['weth']
    init = bytes.fromhex(published['initCode'][2:])
    # Compiler CODECOPY then RETURN of exactly 0xc34 bytes starting at 0x17c.
    assert init[0x16d:0x17c] == bytes.fromhex('5b610c348061017c6000396000f300')
    sepolia = init[0x17c:]
    assert len(runtime) == len(sepolia) == 0xc34 and runtime[:-43] == sepolia[:-43]
    assert sepolia[-2:] == runtime[-2:] == bytes.fromhex('0029')
    assert keccak(sepolia) == published['runtimeCodeHash']
    for code in (runtime, sepolia):
        p, ops, reverts = 0, [], 0
        while p < len(code):
            op = code[p]
            if op == 0xfd:
                assert ops[-2:] == [(0x60, b'\x00'), (0x80, b'')]
                reverts += 1
            width = op - 0x5f if 0x60 <= op <= 0x7f else 0
            ops.append((op, code[p + 1:p + 1 + width]))
            p += 1 + width
        assert reverts == 14
    for network in ('mainnet', 'mainnet-no', 'sepolia', 'sepolia-no'):
        path = ROOT / f'docs/{network}-deployment-addresses.json'
        data = json.loads(path.read_bytes())
        steps = {s['id']: s for s in data['deploymentSteps']}
        net = data['network']
        words = lambda hexdata: [hexdata[i:i + 64] for i in range(0, len(hexdata), 64)]
        word = lambda value: value.lower().removeprefix('0x').rjust(64, '0')
        args = words(steps['securityPoolFactory']['constructorArguments'])
        for ix, key in [(3, 'openOracle'), (4, 'zoltar'), (6, 'sharedPoolPriceFeedFactory'),
                        *enumerate(MODULES, 9)]:
            assert args[ix] == word(steps[key]['address'])
        assert len(args) == 18 and '0x' + args[8] == expected_pool
        assert words(steps['zoltar']['constructorArguments'])[1] == word(net['genesisRepTokenAddress'])
        if net['chainId'] == 1:
            profile, _, zoltar, _, rep, _ = next(p for p in ident['PROFILES'] if p[1] == network)
            ident['check_configuration'](data, path, profile, zoltar, old['FACTORIES'][profile], rep)
            assert net['wethAddress'] == address
        else:
            assert net['chainId'] == 11155111 and net['wethAddress'] == published['address']
            assert steps['reputationToken']['label'] == 'GenesisReputationToken'
            assert steps['reputationToken']['address'] == net['genesisRepTokenAddress']
        print(network, 'configured WETH', net['wethAddress'], 'genesis REP', net['genesisRepTokenAddress'])


def installation(sources):
    bindings = {
        'factories/SecurityPoolFactory': ['keccak256(creationCode) == securityPoolCreationCodeHash',
            'sharedPriceFeeds[securityPool][universeId] = address(feed)',
            'deploySharedPoolPriceFeed(openOracle, securityPoolPriorityFees[securityPool], securityPool, universeId, zoltar.getRepToken(universeId)'],
        'SecurityPool': ['collateralToken = origin.collateralToken', 'services = deployment.services.create(address(this))',
            'settlement = deployers.settlement.create(address(this))', 'settlement.initialize(deployers.books.create(address(settlement)',
            'forkController = deployers.forks.create(address(this), zoltar)',
            'capitalImplementation = deployers.capital.createImplementation(zoltar, statoblastSecurityMultiplierBps, minimumCommitmentAttoEth, deployers.fees)',
            'capital = deployers.capital.create(capitalImplementation, universeId)',
            'capital.initialize(deployers.commitments.create(address(capital)), purchaseStreams, resolutionStreams, forkController, address(services))',
            'capitalLedger[universeId] = capital'],
        'SecurityPoolModuleDeployers': ['new SecurityPoolCapitalLifecycleDelegate()', 'new SecurityPoolCapitalRepairAuctionDelegate()',
            'new SecurityPoolCommitmentIndex()', 'new SecurityPoolCapitalFeeStreams()', 'type(SecurityPoolCapitalLedger).creationCode',
            'implementation.zoltar().getRepToken(universeId)', 'abi.encodePacked(universeId, rep)'],
        'SecurityPoolForkCoordinator': ['securityPool.repairAuctionDeployer().create(', 'branch.repairAuction = repairAuction',
            'return branches[universeId].repairAuction'],
        'SecurityPoolRepairAuction': ['engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken)'],
        'SecurityPoolCapitalRepairAuctionDelegate': ['auction = _repairAuction(forkAuthority, universeId())'],
        'SecurityPoolCapitalLedger': ['repToken().safeTransferFrom(owner, address(this), amount)'],
        'SecurityPoolCapitalLifecycleDelegate': ['repToken().safeTransfer(recipient, amount)'],
    }
    for stem, terms in bindings.items():
        src = sources[f'contracts/statoblast/{stem}.sol']
        for term in terms:
            assert term in src, (stem, term)
    zoltar = sources['contracts/Zoltar.sol']
    assert 'reputationToken: ReputationToken(address(_genesisReputationToken))' in zoltar
    assert 'new ReputationToken{salt: bytes32(uint256(childUniverseId))}(address(this))' in zoltar


if __name__ == '__main__':
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument('--solc', required=True)
    args.add_argument('--lean', required=True)
    args.add_argument('--records', type=Path, help='optional cache of the mainnet WETH verification record')
    args.add_argument('--edges', type=Path, help='optional local TSV output of the full derived call graph')
    opt = args.parse_args()
    compile_sources = runpy.run_path(str(INV31.parent / 'inv64/bind-source.py'))['compile_sources']
    compile_sources.__globals__['BASELINE'] = BASE
    sources, compiled = compile_sources(ROOT, opt.solc)
    runpy.run_path(str(INV31 / 'OrdinaryRecovery/replay.py'))['inspect'](sources, compiled)
    install_edges = runpy.run_path(str(HERE / 'graph.py'))['audit'](sources, compiled)
    if opt.edges:
        opt.edges.write_text('caller\tfunction\ttarget\tmember\n' +
                             ''.join('\t'.join(e) + '\n' for e in install_edges))
    installation(sources)
    window = runpy.run_path(str(INV31 / 'ProductionWindow/replay.py'))
    artifact, file_id, feed_source = window['compile_feed'](opt.solc)
    assert window['check'](artifact, file_id, feed_source) == (209, 2276, 2472)
    after = runpy.run_path(str(INV31 / 'AfterFailure/replay.py'))
    after['allocator_census'](artifact)
    after['warm_pricing'](artifact, after['batch'].compile_getter(opt.solc), feed_source)
    verify_manifests(opt.records, creation_hash(opt.solc))
    with tempfile.TemporaryDirectory() as work:
        for folder, mod in [('ProductionWindow','Window'), ('BatchWindow','Batch'), ('OrdinaryRecovery','Recovery'),
                            ('AfterFailure','AfterFailure'), ('ConfiguredReturns','Configured')]:
            proof = subprocess.run([opt.lean, '-s', '65536', '-DwarningAsError=true', '-o', str(Path(work) / (mod + '.olean')),
                                    mod + '.lean'], cwd=INV31/folder, env=dict(os.environ, LEAN_PATH=work),
                                   text=True, capture_output=True)
            print(proof.stdout + proof.stderr, end='')
            proof.check_returncode()
            assert 'sorryAx' not in proof.stdout
        assert proof.stdout.splitlines() == [
            "'ConfiguredReturns.configuredSuffix' depends on axioms: [propext, Classical.choice, Quot.sound]",
            "'ConfiguredReturns.classified' does not depend on any axioms",
            "'ConfiguredReturns.everyReturn' depends on axioms: [propext, Quot.sound]",
        ]
