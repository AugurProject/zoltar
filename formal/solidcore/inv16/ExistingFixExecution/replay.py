"""Replay INV-16's three-arm public theorem and deployed coordinator fixture."""

import argparse
import os
from pathlib import Path
import re
import runpy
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

sys.dont_write_bytecode = True

from bind_execution import ir_digests
from fixture import deploy

HERE = Path(__file__).resolve().parent
INV16 = HERE.parent
ROOT = HERE.parents[3]
BASELINE = '2241065faf'
CORE = {'propext', 'Quot.sound'}
EXPECTED = {
    'Inv16ExistingFixExecution': {
        'hitStore_eq': CORE,
        'hitTailCut': CORE,
        'FreshArm.sound': CORE,
        'preparedReturn': CORE | {'Classical.choice'},
        'publicLineage': CORE | {'Classical.choice'},
    },
    'QueryFrame': {'runTree_frame': CORE, 'publicRead_frame': CORE, 'hitQueryFrame': CORE},
}


def audit(module, output, namespace='ExistingFixExecution', expected=None):
    reports = re.findall(
        rf"^'Inv16FreshRoot\.{namespace}\.([^']+)' "
        r"(?:depends on axioms:\s*\[([^\]]*)\]|does not depend on any axioms)$", output, re.M,
    )
    actual = {name: {part.strip() for part in body.split(',') if part.strip()} for name, body in reports}
    if len(reports) != len(actual) or actual != (EXPECTED[module] if expected is None else expected):
        raise SystemExit(f'Incorrect exact axiom report for {module}: {actual}')


def main():
    parser = argparse.ArgumentParser(description=__doc__, add_help=False)
    parser.add_argument('--anvil', required=True, type=Path)
    args, remaining = parser.parse_known_args()
    anvil = args.anvil.resolve()
    sys.argv[1:] = remaining
    PR3.require_clean(ROOT, BASELINE, ['formal/solidcore/inv11', 'formal/solidcore/inv16', 'solidity/contracts',
                                       f':(exclude){HERE.relative_to(ROOT)}/**'])

    native = runpy.run_path(str(INV16 / 'NativePrepare/replay.py'))
    runner = native['main'].__globals__
    runner['REPORTS'].pop('NativePrepareExamples', None)
    compile_source = runner['compile_source']

    bind_native = runner['bind_native']

    def bind(solc, sources, helpers, layout):
        bind_native(solc, sources, helpers, layout)
        with TemporaryDirectory(prefix='inv16-existing-layout-') as tmp:
            subprocess.run(
                [sys.executable, INV16 / 'SetterStorage/bind_setter.py', solc,
                 Path(tmp) / 'Inv16GetterLayout.lean'],
                cwd=ROOT, env={**os.environ, 'PYTHONPATH': str(INV16 / 'Getter')}, check=True,
            )
        actual = ''.join(f'{digest} {name}\n' for name, digest in ir_digests(solc, sources, helpers))
        if actual != (HERE / 'ir.sha256').read_text():
            raise SystemExit(f'Changed execution-cut IR at {BASELINE}:\n{actual}')
        print('Bound exact child-key, prepared leave, parent/getter/publication, and outer return IR', flush=True)
        deploy(solc, anvil, sources)

    def compile_focused(lean, env, source, output):
        result = compile_source(lean, env, source, output)
        if source.stem == 'Inv16NativePrepare':
            zero = INV16 / 'TailExecution/Inv16TailExecution.lean'
            audit(zero.stem, compile_source(lean, env, zero, output), 'TailExecution', {
                'SetterSlots.separate': {'propext'},
                'ZeroExecution.reached': CORE,
                'onZero': CORE,
                'zeroTailCut': CORE,
                'freshPublic': CORE | {'Classical.choice'},
            })
            for module in EXPECTED:
                path = HERE / f'{module}.lean'
                if re.search(r'\b(sorry|admit|axiom|unsafe|native_decide)\b', path.read_text()):
                    raise SystemExit(f'Proof escape hatch in {path}')
                audit(module, compile_source(lean, env, path, output))
        return result

    runner['bind_native'] = bind
    runner['compile_source'] = compile_focused
    runner['main']()
    print('INV-16 ExistingFixExecution replay passed')


if __name__ == '__main__':
    try:
        main()
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output)
        raise SystemExit(error.returncode) from error
