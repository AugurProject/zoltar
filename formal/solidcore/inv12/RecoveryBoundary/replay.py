"""Replay the source-bound INV-12 first recovery proof."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = 'e5062a58ccb8998d876ea3bea7210f2977846abb'
CATALOGUE = REPO / 'docs/reference/invariants.html'
INV12 = HERE.parent
INV11 = INV12.parent / 'inv11'
SOLIDITY = REPO / 'solidity/contracts'
NAMESPACE = 'Inv12.RecoveryBoundary'
THEOREMS = {
    'at_cutoff', 'refreeze_at_recovery', 'after_cutoff', 'cutoff_keys', 'fully_chosen', 'decomposition',
    'empty_choices', 'grouped_funding', 'repeated_child_example', 'grouped_example', 'partial_example',
}
FOUNDATIONS = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_inputs():
    for line in (HERE / 'inputs.sha256').read_text(encoding='utf-8').splitlines():
        digest, relative = line.split('  ', 1)
        require(PR3.pin_matches(relative, digest, (REPO / relative).read_bytes()),
                f'Source or proof dependency differs from {BASELINE}: {relative}')


def binding():
    coordinator = (SOLIDITY / 'statoblast/SecurityPoolForkCoordinator.sol').read_text()
    zoltar = (SOLIDITY / 'Zoltar.sol').read_text()
    constants = (SOLIDITY / 'Constants.sol').read_text()
    for source, clause in (
        (coordinator, "require(block.timestamp < zoltar.getForkChoiceDeadline(source), 'Fork choice window closed');"),
        (coordinator, "require(block.timestamp >= zoltar.getForkChoiceDeadline(source), 'Fork choices still open');"),
        (zoltar, 'uint256 forkTime = universes[universeId].forkTime;'),
        (zoltar, 'return forkTime == 0 ? 0 : forkTime + Constants.FORK_CHOICE_TIME;'),
        (zoltar, 'universe.forkTime = block.timestamp;'),
        (zoltar, "require(universe.forkTime == 0, 'Universe already forked');"),
    ):
        require(source.count(clause) == 1, f'Expected one source clause: {clause}')
    # Check the direct writers in the pinned coordinator.
    for field, expected in {
        'chosenBacking': ['+= rep;'],
        'chosenCommitment': ['+= commitment;'],
        'parentCash': ['= Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);'],
        'assignedCash': ['+= branch.parentCash - previousCash;'],
        'recoveryFunded': ['= true;'],
        'neutralCash': ['= fork.cash - fork.assignedCash;'],
    }.items():
        writes = re.findall(rf'\.{field}\s*((?:[+*/%-]?=)(?!=)[^;]+;)', coordinator)
        require(writes == expected, f'Unexpected direct writes to coordinator field: {field}')
    period, = re.findall(r'uint256 constant FORK_CHOICE_TIME = (\d+) weeks;', constants)
    recovery = re.compile(
        r'_freeze\(source\);\s+require\(block.timestamp >= zoltar.getForkChoiceDeadline'
        r"\(source\), 'Fork choices still open'\);\s+"
        r'SecurityPoolSettlementBook.Question memory question = _recoveryQuestion\(source, questionId\);'
    )
    funding = re.compile(
        r'if \(!fork.recoveryFunded\) \{\s+fork.recoveryFunded = true;\s+'
        r'fork.neutralCash = fork.cash - fork.assignedCash;\s+'
        r'if \(fork.neutralCash != 0\) settlement.withdrawForkRecoveryCash\(source, fork.neutralCash\);\s+\}'
    )
    require(recovery.search(coordinator) and funding.search(coordinator),
            'Expected the deadline check and ordered first funding write')
    return f"""namespace Inv12.SourceGuard
def deadline (forkTime : Nat) : Nat := if forkTime = 0 then 0 else forkTime + {period} * 7 * 24 * 60 * 60
def choose (timestamp deadline : Nat) : Prop := timestamp < deadline
def recover (timestamp deadline : Nat) : Prop := deadline ≤ timestamp
end Inv12.SourceGuard
"""


def audit(output):
    pending = set(THEOREMS)
    for line in output.splitlines():
        report = re.fullmatch(
            rf"'{re.escape(NAMESPACE)}\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        require(report is not None, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= FOUNDATIONS),
                f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def replay(solc, lean, work):
    verify_inputs()
    gross = runpy.run_path(str(INV11 / 'GrossShare/replay.py'))
    gross['verify_imports']()
    inv11 = runpy.run_path(str(INV11 / 'replay.py'))
    inv12 = runpy.run_path(str(INV12 / 'check.py'))
    keyed = runpy.run_path(str(INV12 / 'Choices/check.py'))
    inv12['bind_claim'](CATALOGUE.read_text(encoding='utf-8'))
    keyed['verify_solidity'](solc, work)
    projection = inv11['projection']
    projection.__globals__['BASELINE'] = BASELINE
    for name, source in (
        ('Inv11Source', projection(solc)),
        ('Inv12Source', inv12['projection']()),
        ('RecoverySource', binding()),
    ):
        (work / f'{name}.lean').write_text(source, encoding='utf-8')
    for path in (INV11 / 'Inv11.lean', INV12 / 'Inv12.lean', INV12 / 'Choices/Choices.lean',
                 INV11 / 'GrossShare/GrossShare.lean', HERE / 'RecoveryBoundary.lean'):
        shutil.copyfile(path, work / path.name)

    env = dict(os.environ, LEAN_PATH=str(work))
    env.pop('LEAN_SRC_PATH', None)
    version = subprocess.check_output([lean, '--version'], cwd=work, env=env, text=True)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    command = [lean, '-DwarningAsError=true']
    for name in ('Inv11Source', 'Inv11', 'Inv12Source', 'Inv12', 'Choices', 'GrossShare', 'RecoverySource'):
        subprocess.run([*command, '-o', f'{name}.olean', f'{name}.lean'],
                       cwd=work, env=env, check=True, stdout=subprocess.PIPE, text=True)
    result = subprocess.run([*command, '-o', 'RecoveryBoundary.olean', 'RecoveryBoundary.lean'],
                            cwd=work, env=env, text=True, stdout=subprocess.PIPE)
    print(result.stdout, end='')
    require(result.returncode == 0, 'Recovery boundary Lean check failed')
    audit(result.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc = str(Path(shutil.which(args.solc) or args.solc).absolute())
    launcher = str(Path(shutil.which(args.lean) or args.lean).absolute())
    prefix = subprocess.check_output([launcher, '--print-prefix'], cwd=REPO, text=True).strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    with TemporaryDirectory(prefix='inv12-recovery-boundary-') as tmp:
        replay(solc, lean, Path(tmp))
    print('INV-12 recovery boundary source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
