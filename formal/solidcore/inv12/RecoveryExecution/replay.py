"""Rebuild the pinned INV-12 dependencies and replay the compiled funding cut."""

import argparse
import os
from pathlib import Path
import re
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch

from lower import BASE, HERE, REPO, lower, require

PCQ = {'propext', 'Classical.choice', 'Quot.sound'}
AXIOMS = {
    'RecoveryMachine': {},
    'RecoveryLowered': {},
    'RecoveryExecution': {
        'skipFunded': {'propext', 'Quot.sound'},
        'checkedUnderflow': {'propext', 'Quot.sound'},
        'firstFunding': PCQ,
        'decodedSource': PCQ,
        'committedFullChoice': PCQ,
    },
    'RecoveryExamples': dict.fromkeys(
        ('positiveBasket', 'zeroBasket', 'fundedSkips', 'underflowPanics'), {'propext', 'Quot.sound'}),
}


def audit(output, module):
    pattern = (r"'Inv12\.RecoveryExecution\.([\w.]+)' "
               r"(?:depends on axioms: \[([^\]]+)\]|does not depend on any axioms)")
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    require(len(matches) == len(found) and found == AXIOMS[module] and
            not re.sub(pattern, '', output).strip(), f'Unexpected {module} axiom reports:\n{output}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, core = (args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve())
    committed_path = 'formal/solidcore/inv12/CommittedAllocation/replay.py'
    with TemporaryDirectory(prefix='inv12-recovery-execution-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        # The archive helper sets up the alternate object store for nested pins.
        bootstrap = runpy.run_path(str(REPO / committed_path))
        with patch.dict(bootstrap['archive'].__globals__, BASE=BASE):
            bootstrap['archive'](repo)
        committed = runpy.run_path(str(repo / committed_path))
        with patch.dict(committed['replay'].__globals__,
                        AXIOMS={'CommittedAllocation': committed['AXIOMS']['CommittedAllocation']}):
            committed['replay'](repo, work, lean, solc, core)
        lower(work, solc)

        paths = [work, work / 'delivery', core / '.lake/build/lib/lean',
                 *sorted((core / '.lake/packages').glob('*/.lake/build/lib/lean'))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, paths)))
        env.pop('LEAN_SRC_PATH', None)
        for module in AXIOMS:
            src = work / f'{module}.lean'
            if module != 'RecoveryLowered':
                src.write_bytes((HERE / src.name).read_bytes())
            run = subprocess.run([lean, '-DwarningAsError=true', '-o', f'{module}.olean', src.name],
                                 cwd=work, env=env, text=True, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT)
            print(run.stdout, end='', flush=True)
            run.check_returncode()
            audit(run.stdout, module)


if __name__ == '__main__':
    main()
