#!/usr/bin/env python3
"""Replay INV-59 entry reads at the published source and interpreter baseline."""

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
DELIVERY = INV59 / 'CanonicalDelivery'
BASELINE = '50b17d0297bc31ab6170ce60165718e190effe16'
sys.dont_write_bytecode = True
sys.path.insert(0, str(INV59))
from replay import REPO, Source, compile_sources, project, require, run


def pinned(path):
    relative = path.relative_to(REPO)
    require(PR3.matches(relative, run('git', 'show', f'{BASELINE}:{relative}'), path.read_bytes(), REPO),
            f'Changed reviewed input: {relative}')


def check_entries(source):
    services = 'SecurityPoolServices'
    ledger = 'SecurityPoolCapitalLedger'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    state = 'SecurityPoolCapitalState'
    index = 'SecurityPoolCommitmentTree'
    for contract, name, parameters in (
        (services, 'withdrawCapitalCash', []),
        (services, 'flushBurn', ['uint248']),
        (ledger, 'flushBurn', []),
        (ledger, 'claimEarnings', ['address']),
        (lifecycle, 'claimEarnings', ['address']),
        ('SecurityPoolSettlement', 'withdrawServiceFees', []),
    ):
        entry = source.member(contract, name)
        require(entry['visibility'] == 'external'
                and not entry['returnParameters']['parameters']
                and [p['typeDescriptions']['typeString']
                     for p in entry['parameters']['parameters']] == parameters,
                f'Changed entry ABI: {contract}.{name}')

    for contract, name, expected in (
        (services, 'pendingCapitalCash', 'mapping(address => uint256)'),
        (services, 'pendingBurnCash', 'mapping(uint248 => uint256)'),
        (state, 'pendingBurnCash', 'uint256'),
        (state, 'pendingServiceCash', 'uint256'),
        (state, 'reportOwner', 'address'),
        (state, 'owners', 'mapping(address => struct SecurityPoolCapitalState.OwnerState)'),
        (index, 'positions', 'mapping(uint96 => struct SecurityPoolCommitmentTree.Position)'),
        (index, 'nodes', 'mapping(uint256 => struct SecurityPoolCommitmentTree.Node)'),
        ('SecurityPoolSettlement', 'pendingServiceFees', 'uint256'),
    ):
        declaration = source.member(contract, name)
        require(declaration['stateVariable'] and declaration['typeDescriptions']['typeString'] == expected,
                f'Changed storage key or value type: {contract}.{name}')
    for contract, struct, field, expected in (
        (state, 'OwnerState', 'account', 'struct SecurityPoolCapitalState.Owner'),
        (state, 'Owner', 'feesAttoEth', 'uint256'),
        (state, 'Owner', 'positionId', 'uint96'),
        (index, 'Position', 'node', 'uint256'),
        (index, 'Node', 'ethFees', 'uint128'),
    ):
        member, = (m for m in source.member(contract, struct)['members'] if m['name'] == field)
        require(member['typeDescriptions']['typeString'] == expected,
                f'Changed storage field: {contract}.{struct}.{field}')

    source.body(ledger, '_checkpointAccounting', [
        'if (importing) return;', 'if (checkpointing) return;', 'checkpointing = true;',
        'ICapitalServiceAccounting(services).checkpointCapitalFees(universeId(), uint48(Math.min(effectiveTime(), priceValidUntil)));',
        '_creditEarnings(feeStreams.checkpoint() + resolutionFeeStreams.checkpoint());',
        'checkpointing = false;',
    ])
    source.body('SecurityPoolCapitalDelegate', 'onlyDelegateCall', [
        "require(address(this) != implementation, 'Only capital delegatecall');", '_',
    ])
    initialize = source.member(ledger, 'initialize')['body']
    for statement in (
        "require(index.capitalLedger() == address(this), 'Wrong commitment authority');",
        'commitmentIndex = index;',
        'services = serviceAuthority;',
    ):
        require(any(source.text(node).removesuffix(';') == statement.removesuffix(';')
                    for node in initialize['statements']),
                f'Missing ledger installation binding: {statement}')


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
                    canonical / 'replay.py', INV58 / 'Withdrawal/replay.py', DELIVERY / 'replay.py']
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
        'Delivery': DELIVERY / 'Delivery.lean',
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
    check_entries(source)
    runpy.run_path(str(INV59 / 'Payout/replay.py'))['check_owner'](source)
    delivery = runpy.run_path(str(DELIVERY / 'replay.py'))
    delivery['check_balance_calls'](source)
    delivery['check_installation_edges'](source)
    inv58 = runpy.run_path(str(canonical / 'replay.py'))
    inv58['check_weth'](inv58['withdrawal_dependency'](), solc)

    with TemporaryDirectory(prefix='inv59-entry-reads-') as directory:
        work = Path(directory)
        for module, path in modules.items():
            content = path.read_text().replace('@BURN_ADDRESS@', str(burn))
            if module.startswith('Base'):
                content = re.sub(r'^import (Model|Source)$', r'import Base\1', content, flags=re.MULTILINE)
            (work / f'{module}.lean').write_text(content)
        local = ('EntryReads', 'EntryExamples')
        for module in local:
            content = (HERE / f'{module}.lean').read_text()
            roots = re.findall(r'^#print axioms ([\w.]+)$', content, re.MULTILINE)
            declarations = re.findall(r'^(?:private )?theorem (\w+)', content, re.MULTILINE)
            require(sorted(declarations) == sorted(roots), f'Unaudited declarations in {module}')
            (work / f'{module}.lean').write_text(content)
        count = sum(shared['compile_module'](work, lean, module) for module in [*modules, *local])
    print(f'PASS: INV-59 entry reads with {count} axiom reports at {BASELINE}')


if __name__ == '__main__':
    main()
