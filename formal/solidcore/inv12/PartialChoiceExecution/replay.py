"""Run canonical local recovery and check its observed projection in Lean."""

import argparse
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch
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
BASE = '4d1c70a49e0753255fa42c04c5fec2d5414572a4'
SCALARS = ('source', 'cash', 'commitment', 'assigned', 'neutralBefore', 'neutral',
           'residual', 'residualAfter', 'payout', 'deadline', 'choiceTime', 'recoveryTime')
ARRAYS = ('keys', 'branchCommitments', 'branchCash')
FLAGS = ('fundedBefore', 'fundedAfter')


def natural(value):
    if not isinstance(value, str) or re.fullmatch(r'0|[1-9][0-9]*', value) is None:
        raise ValueError(f'Expected a decimal natural, got {value!r}')
    return value


def generate_observations(work):
    env = dict(os.environ, PATH=f'{REPO}/node_modules/.bin{os.pathsep}{os.environ["PATH"]}')
    run = subprocess.run(
        ['bun', './tooling/testing/bun-test.mts', '--tsconfig-override', './tsconfig.json',
         str(HERE / 'execution.test.ts')],
        cwd=REPO, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    print(run.stdout, end='', flush=True)
    run.check_returncode()
    row, = re.findall(r'^INV12_OBSERVED (.+)$', run.stdout, flags=re.MULTILINE)
    values = json.loads(row)
    lines = ['namespace Inv12.PartialChoiceExecution.Observed']
    for name in SCALARS:
        lines.append(f'def {name} : Nat := {natural(values[name])}')
    for name in ARRAYS:
        a, b, c = map(natural, values[name])
        lines.append(f'def {name} : List Nat := [{a}, {b}, {c}]')
    for name in FLAGS:
        if type(values[name]) is not bool:
            raise ValueError(f'Expected a boolean for {name}')
        lines.append(f'def {name} : Bool := {str(values[name]).lower()}')
    lines.append('end Inv12.PartialChoiceExecution.Observed')
    (work / 'Observed.lean').write_text('\n'.join(lines) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, core = (args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve())
    paths = ['solidity', 'shared', 'tooling', 'ui/coreShared', 'ui/zoltarShared', 'ui/statoblastShared', 'package.json', 'bun.lock', 'bunfig.toml',
             'tsconfig.json', 'bun-test-setup.ts', 'docs/reference/invariants.html', 'formal/solidcore/inv12/CommittedAllocation']
    PR3.require_clean(REPO, BASE, paths)
    if not (REPO / 'node_modules').is_dir():
        raise SystemExit('Install the pinned dependencies with bun install --frozen-lockfile')
    subprocess.run(['bun', 'run', 'ensure-contract-artifacts'], cwd=REPO, check=True)

    subprocess.run(['bun', 'run', 'generate:ui-contract-artifact'], cwd=REPO, check=True)

    published = runpy.run_path(str(HERE.parent / 'CommittedAllocation/replay.py'))
    with TemporaryDirectory(prefix='inv12-partial-execution-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        generate_observations(work)
        published['archive'](repo)
        build = published['replay']
        with patch.dict(build.__globals__, AXIOMS={'CommittedAllocation': published['AXIOMS']['CommittedAllocation']}):
            build(repo, work, lean, solc, core)

        paths = [work, work / 'delivery', core / '.lake/build/lib/lean',
                 *sorted((core / '.lake/packages').glob('*/.lake/build/lib/lean'))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, paths)))
        env.pop('LEAN_SRC_PATH', None)
        subprocess.run([lean, '-DwarningAsError=true', '-o', 'Observed.olean', 'Observed.lean'],
                       cwd=work, env=env, check=True)
        proof = work / 'PartialChoiceExecution.lean'
        proof.write_bytes((HERE / proof.name).read_bytes())
        result = subprocess.run([lean, '-DwarningAsError=true', proof.name], cwd=work, env=env,
                                text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        out = result.stdout
        print(out, end='')
        result.check_returncode()
        expected = {
            'committedPartialExceeds': {'propext', 'Classical.choice', 'Quot.sound'},
            'observedPartialExceeds': {'propext', 'Classical.choice', 'Quot.sound'},
        }
        pattern = r"'Inv12\.PartialChoiceExecution\.(\w+)' (?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)"
        reports = re.findall(pattern, out)
        found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in reports}
        if len(reports) != len(expected) or found != expected or re.sub(pattern, '', out).strip():
            raise SystemExit('Unexpected partial-choice axiom reports')


if __name__ == '__main__':
    main()
