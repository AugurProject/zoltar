"""Replay the source-bound INV-11 gross share composition."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = '2d7e4fe31a07397960473d8efad4b83783b639b0'
THEOREMS = {
    'frozen_operands', 'later_freeze', 'derived_share', 'agrees_with_inv11',
    'floor_bounds', 'choice_operands', 'reordering', 'grouping', 'interleaved_example',
}
FOUNDATIONS = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify_imports():
    pending = {
        'formal/solidcore/inv11/Inv11.lean', 'formal/solidcore/inv11/replay.py',
        'formal/solidcore/inv12/Inv12.lean', 'formal/solidcore/inv12/check.py',
        'formal/solidcore/inv12/sources.sha256', 'formal/solidcore/inv12/Choices/Choices.lean',
        'formal/solidcore/inv12/Choices/check.py', 'formal/solidcore/inv12/Choices/inputs.sha256',
    }
    for line in (HERE / 'imports.sha256').read_text(encoding='utf-8').splitlines():
        digest, path = line.split('  ', 1)
        require(path in pending, f'Unexpected or duplicate dependency: {path}')
        pending.remove(path)
        require(sha256((REPO / path).read_bytes()).hexdigest() == digest,
                f'Proof dependency differs from {BASELINE}: {path}')
    require(not pending, f'Missing proof dependencies: {sorted(pending)}')


def verify_axioms(output):
    pending = set(THEOREMS)
    for line in output.splitlines():
        report = re.fullmatch(
            r"'Inv11\.GrossShare\.(\w+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)",
            line,
        )
        require(report is not None, f'Unexpected Lean output: {line}')
        name, axioms = report.groups()
        require(name in pending and (not axioms or set(axioms.split(', ')) <= FOUNDATIONS),
                f'Unexpected axiom report: {line}')
        pending.remove(name)
    require(not pending, f'Missing axiom reports: {sorted(pending)}')


def replay(solc, lean, work):
    verify_imports()
    inv11 = runpy.run_path(str(HERE.parent / 'replay.py'))
    inv12 = runpy.run_path(str(HERE.parents[1] / 'inv12/check.py'))
    choices = runpy.run_path(str(HERE.parents[1] / 'inv12/Choices/check.py'))
    choices['verify_solidity'](solc, work)
    inv11['bind_claim']((REPO / inv11['CATALOGUE']).read_text(encoding='utf-8'))
    # Reuse the ordered AST checks against this package's baseline.
    projection = inv11['projection']
    projection.__globals__['BASELINE'] = BASELINE
    for name, source in (
        ('Inv11Source', projection(solc)),
        ('Inv12Source', inv12['projection']()),
    ):
        (work / f'{name}.lean').write_text(source, encoding='utf-8')
    for path in (HERE.parent / 'Inv11.lean', HERE.parents[1] / 'inv12/Inv12.lean',
                 HERE.parents[1] / 'inv12/Choices/Choices.lean', HERE / 'GrossShare.lean'):
        shutil.copyfile(path, work / path.name)

    env = dict(os.environ, LEAN_PATH=str(work))
    env.pop('LEAN_SRC_PATH', None)
    version = subprocess.check_output([lean, '--version'], cwd=work, env=env, text=True)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    command = [lean, '-DwarningAsError=true']
    for name in ('Inv11Source', 'Inv11', 'Inv12Source', 'Inv12', 'Choices'):
        subprocess.run([*command, '-o', f'{name}.olean', f'{name}.lean'],
                       cwd=work, env=env, check=True)
    result = subprocess.run([*command, 'GrossShare.lean'], cwd=work, env=env,
                            text=True, stdout=subprocess.PIPE)
    print(result.stdout, end='')
    require(result.returncode == 0, 'Gross share Lean check failed')
    verify_axioms(result.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc = str(Path(shutil.which(args.solc) or args.solc).absolute())
    # Resolve an Elan shim in the checkout before switching to temporary storage.
    launcher = str(Path(shutil.which(args.lean) or args.lean).absolute())
    prefix = subprocess.check_output([launcher, '--print-prefix'], cwd=REPO, text=True)
    lean = str(Path(prefix.strip()) / 'bin' / 'lean')
    with TemporaryDirectory(prefix='inv11-gross-share-') as tmp:
        replay(solc, lean, Path(tmp))
    print('INV-11 gross share source binding and Lean theorem audit passed')


if __name__ == '__main__':
    main()
