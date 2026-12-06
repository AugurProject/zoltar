#!/usr/bin/env python3
"""Replay the source-bound INV-59 WETH delivery correspondence."""

import argparse
from pathlib import Path
import re
import runpy
import shutil
import subprocess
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
SERVICE = INV59 / 'ServiceWrites'
BASELINE = 'fd1498b84e2527472e6cb584dc394ad9b9ae2683'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INV59))
from replay import REPO, Source, compile_sources, nodes, project, require, run


def pinned(path):
    relative = path.relative_to(REPO)
    require(PR3.matches(relative, run('git', 'show', f'{BASELINE}:{relative}'), path.read_bytes(), REPO),
            f'Changed reviewed input: {relative}')


def check_balance_calls(source):
    interface, = (node for ast in source.asts if ast['absolutePath'] == 'contracts/IERC20.sol'
                  for node in ast['nodes'] if node.get('name') == 'IERC20')
    getter, = (node for node in interface['nodes'] if node.get('name') == 'balanceOf')
    require(getter['visibility'] == 'external' and getter['stateMutability'] == 'view'
            and [p['typeDescriptions']['typeString'] for p in getter['parameters']['parameters']] == ['address']
            and [p['typeDescriptions']['typeString'] for p in getter['returnParameters']['parameters']] == ['uint256'],
            'Changed IERC20 balance ABI')
    require(source.dispatch('IERC20', 'balanceOf(address)') == '70a08231', 'Changed balance selector')
    body = source.member('Collateral', 'send')['body']
    calls = [node for node in nodes(body)
             if node['nodeType'] == 'MemberAccess' and node['memberName'] == 'balanceOf']
    require(len(calls) == 4 and all(node['referencedDeclaration'] == getter['id'] for node in calls),
            'Expected four typed IERC20 balance reads')
    transfer, = (node for node in interface['nodes'] if node.get('name') == 'transfer')
    safe_transfer = source.member('SafeERC20Ops', 'safeTransfer')['body']
    require(any(node.get('referencedDeclaration') == transfer['id'] for node in nodes(safe_transfer)),
            'Unbound SafeERC20 transfer selector')


def check_installation_edges(source):
    source.body('SecurityPoolSettlementDeployer', 'create', [
        'return new SecurityPoolSettlement(authority, ICollateralConfig(authority).collateralToken());',
    ])
    edges = {
        'SecurityPool': (
            'collateralToken = origin.collateralToken;',
            'services = deployment.services.create(address(this));',
            'settlement = deployers.settlement.create(address(this));',
            'settlement.initialize(deployers.books.create(address(settlement), minimumOutcomeRate), '
            'address(services), originUniverseId, CheckedCast.toUint48(block.timestamp));',
        ),
        'SecurityPoolSettlement': ('collateralToken = token;', 'services = serviceAuthority;'),
        'SecurityPoolServicesDeployer': ('_deploy(abi.encode(authority))',),
        'SecurityPoolServices': ('securityPool = authority;',),
        'SecurityPoolCapitalLedgerDeployer': (
            'abi.encode(msg.sender, zoltar, multiplier, minimumCommitment, lifecycleDelegate, '
            'modules.repairAuctionDelegate())',
            'SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(universeId, rep))',
        ),
        'SecurityPoolCapitalLedger': (
            'securityPool = authority;', 'lifecycleDelegate = lifecycle;', 'services = serviceAuthority;',
        ),
    }
    for contract, fragments in edges.items():
        body = ' '.join(source.text(source.contracts[contract]).split())
        for fragment in fragments:
            require(fragment in body, f'Missing reviewed installation edge in {contract}: {fragment}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((REPO / 'node_modules').is_dir(), 'Install repository dependencies from the lockfile')
    solc, lean = (str(Path(executable).resolve()) if executable else None
                  for executable in (shutil.which(args.solc), shutil.which(args.lean)))
    require(solc and lean, 'Supply solc 0.8.35 and Lean 4.36.0')
    require(subprocess.check_output([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
            'Expected Lean 4.36.0')

    canonical = INV58 / 'CanonicalWithdrawal'
    dependencies = [INV59 / 'replay.py', INV59 / 'Payout/replay.py', SERVICE / 'replay.py',
                    canonical / 'replay.py', INV58 / 'Withdrawal/replay.py']
    modules = {
        f'{prefix}{module}': folder / (f'{module}.lean' + ('.in' if module == 'Source' else ''))
        for folder, prefix in ((INV59, 'Base'), (INV59 / 'Payout', ''))
        for module in ('Model', 'Source', 'Proof')
    }
    modules.update({
        'ServiceWrites': SERVICE / 'ServiceWrites.lean',
        'Inv58': INV58 / 'Inv58.lean',
        'Accounting': INV58 / 'Withdrawal/Accounting.lean',
        'Canonical': canonical / 'Canonical.lean',
    })
    for path in [*dependencies, *modules.values(), REPO / 'tooling/contracts/uniswap-deployment.mts']:
        pinned(path)
    shared = runpy.run_path(str(SERVICE / 'replay.py'))
    catalogue = (REPO / 'docs/reference/invariants.html').read_text()
    entry = catalogue.split('id="inv-59">', 1)[1].split('</details>', 1)[0]
    wording, = re.findall(r'<div class="invariant-property">([^<]+)</div>', entry)
    require(f'> {wording}\n' in (HERE / 'README.md').read_text(), 'Expected literal catalogue entry')

    source = Source(*compile_sources(solc))
    burn = project(source)
    runpy.run_path(str(INV59 / 'Payout/replay.py'))['check_owner'](source)
    check_balance_calls(source)
    check_installation_edges(source)
    inv58 = runpy.run_path(str(canonical / 'replay.py'))
    inv58['check_weth'](inv58['withdrawal_dependency'](), solc)

    with TemporaryDirectory(prefix='inv59-canonical-delivery-') as directory:
        work = Path(directory)
        for module, path in modules.items():
            content = path.read_text().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            (work / f'{module}.lean').write_text(content)
        local = ('Delivery', 'CanonicalExamples')
        for module in local:
            content = (HERE / f'{module}.lean').read_text()
            roots = re.findall(r'^#print axioms ([\w.]+)$', content, re.MULTILINE)
            declarations = re.findall(r'^(?:private )?theorem (\w+)', content, re.MULTILINE)
            require(set(declarations) <= set(roots), f'Unaudited declarations in {module}')
            (work / f'{module}.lean').write_text(content)
        count = sum(shared['compile_module'](work, lean, module) for module in [*modules, *local])
    print(f'PASS: canonical INV-59 delivery with {count} axiom reports at {BASELINE}')


if __name__ == '__main__':
    main()
