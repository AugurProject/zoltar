"""Replay the source-bound first-recovery journal with native Lean and solc."""

import argparse
from contextlib import nullcontext
import os
import re
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
FORMAL = HERE.parents[1]
REPO = FORMAL.parents[1]
BASE = '465ebb92f130d693198d33bdc61a204feffa4ca2'

REPORTS = {
    'Journal': {
        'delivery_moves_piece', 'live_move', 'materialization_frame', 'same_choices', 'inventory_projection',
        'same_bid_delivery', 'at_freeze', 'freeze_frame', 'global_choices', 'accounting_frame', 'foreign_excluded',
        'export_totals', 'first_funding_frame', 'native_slot_ownership', 'funding_amount',
        'cutoff_keys', 'no_late_choice', 'residual_recovery', 'full_recovery',
    },
    'Examples': {
        'complete_at_deadline', 'same_bid_merge', 'pending_blocks_existing_position', 'same_block_closed',
        'native_abi_key',
    },
}


def pinned(*paths):
    PR3.require_clean(REPO, BASE, paths)
    extra = subprocess.check_output(
        ['git', 'ls-files', '--others', '--exclude-standard', '--', *paths], cwd=REPO
    )
    if extra:
        raise SystemExit(f'Unexpected replay input: {extra.decode()}')


def bind_keys():
    anchors = (
        ('UniverseIds.sol', 'child', (
            'return uint248(uint256(keccak256(abi.encode(universeId, outcomeIndex))));',
        )),
        ('Zoltar.sol', 'getChildUniverseId', ('return UniverseIds.child(universeId, outcomeIndex);',)),
        ('statoblast/SecurityPoolForkCoordinator.sol', '_prepare', (
            'child = zoltar.getChildUniverseId(parent, outcome);',
            'Branch storage branch = branches[child];',
            'if (branch.prepared) return child;',
            'securityPool.prepareForkChild(parent, outcome);',
            'branch.parent = parent;',
            'branch.outcome = outcome;',
            'branch.prepared = true;',
        )),
    )
    for file, function, clauses in anchors:
        source = (REPO / 'solidity/contracts' / file).read_text(encoding='utf-8')
        match = re.search(rf'^\tfunction {function}\(.*?^\t}}', source, re.M | re.S)
        rest = ' '.join(match.group().split()) if match else ''
        for clause in clauses:
            _, found, rest = rest.partition(clause)
            if not found:
                raise SystemExit(f'Missing source clause in {file}.{function}: {clause}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--solidcore', required=True, type=Path)
    args = parser.parse_args()
    launcher, solc = (str(Path(shutil.which(exe) or exe).absolute()) for exe in (args.lean, args.solc))
    prefix = subprocess.check_output([launcher, '--print-prefix'], cwd=REPO, text=True).strip()
    lean = str(Path(prefix) / 'bin/lean')
    pinned('solidity/contracts', 'docs/reference/invariants.html',
           *(f'formal/solidcore/{name}' for name in (
               'inv11/Inv11.lean', 'inv11/replay.py', 'inv11/GrossShare', 'inv11/ChildSlots',
               'inv12/Choices', 'inv12/RecoveryBoundary', 'inv12/FullAllocation',
               'inv12/check.py', 'inv12/Inv12.lean',
               'inv22/Delivery', 'inv22/replay.py', 'inv22/Inv22.lean', 'inv22/IndexFees.lean',
               'inv61/Inv61.lean', 'inv61/ClaimOrder',
               'inv62/Inv62Words.lean', 'inv62/Inv62.lean', 'inv62/replay.py',
           )))
    bind_keys()
    recovery = runpy.run_path(str(HERE.parent / 'RecoveryBoundary/replay.py'))
    full = runpy.run_path(str(HERE.parent / 'FullAllocation/replay.py'))
    slots = runpy.run_path(str(FORMAL / 'inv11/ChildSlots/replay.py'))
    delivery = runpy.run_path(str(FORMAL / 'inv22/Delivery/replay.py'))
    with TemporaryDirectory(prefix='inv12-journal-') as tmp:
        work = Path(tmp)
        full['verify_published']()
        full['bind_export_paths']()
        recovery['replay'](solc, lean, work)
        delivery_work = work / 'delivery'
        delivery_work.mkdir()
        # Retain this focused driver's audited modules for the final import.
        with patch.dict(delivery['main'].__globals__,
                        {'TemporaryDirectory': lambda **_: nullcontext(delivery_work)}), \
                patch.object(sys, 'argv', [sys.argv[0], '--lean', lean, '--solc', solc]):
            delivery['main']()
        solidcore = args.solidcore.resolve()
        build = solidcore / '.lake/build/lib/lean'
        packages = sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))
        search = [work, delivery_work, build, *packages]
        slots['verify_key_modules'](search)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, search)))
        env.pop('LEAN_SRC_PATH', None)
        for source in (HERE.parent / 'FullAllocation/FullAllocation.lean',
                       FORMAL / 'inv11/ChildSlots/ChildSlots.lean', HERE / 'Journal.lean',
                       HERE / 'Examples.lean'):
            shutil.copyfile(source, work / source.name)
            output = subprocess.check_output(
                [lean, '-DwarningAsError=true', '-o', source.with_suffix('.olean').name, source.name],
                cwd=work, env=env, text=True, stderr=subprocess.STDOUT,
            )
            if source.parent == HERE:
                audit = recovery['audit']
                audit.__globals__['THEOREMS'] = REPORTS[source.stem]
                audit.__globals__['NAMESPACE'] = f'Inv12.Journal.{source.stem}' if source.stem == 'Examples' else 'Inv12.Journal'
                audit(output)
                print(output, end='')
    print('INV-12 journal replay passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
