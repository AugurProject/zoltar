"""Rebind committed choice writers and check the finite universe-identity implications."""
import argparse
import os
from pathlib import Path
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
FORMAL = HERE.parents[1]
ROOT = FORMAL.parents[1]
BASE = 'da5ce82203436303f1bc2192694b268b4bac5470'
CASH = FORMAL / 'inv11/CashAllocation'
FULL = HERE.parent / 'FullChoice'
COUNT = HERE.parent / 'BranchCount'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--lean', required=True)
    parser.add_argument('--solc', required=True)
    args = parser.parse_args()
    if not subprocess.check_output([args.lean, '--version'], text=True).startswith('Lean (version 4.36.0,'):
        raise SystemExit('Expected Lean 4.36.0')
    if '0.8.35+commit.47b9dedd' not in subprocess.check_output([args.solc, '--version'], text=True):
        raise SystemExit('Expected solc 0.8.35')
    dependencies = [CASH / 'replay.py', CASH / 'CashAllocation.lean', CASH / 'writers.txt',
                    FULL / 'replay.py', FULL / 'FullChoice.lean', COUNT / 'BranchCount.lean']
    PR3.require_clean(ROOT, BASE, dependencies)
    cash = runpy.run_path(str(CASH / 'replay.py'))
    full = runpy.run_path(str(FULL / 'replay.py'))
    with patch.dict(cash['compile_sources'].__globals__, REVISION=BASE):
        sources, ast = cash['compile_sources'](args.solc)
    checked = [path for path, data in ast.items() if 'ast' in data]
    subprocess.run(['git', 'diff', '--exit-code', BASE, '--', *checked], cwd=ROOT, check=True)
    if cash['census'](sources, ast) != (CASH / 'writers.txt').read_text():
        raise SystemExit('Committed choice writer census drift')
    cash['check_operands'](sources, ast)
    full['verify_added_writers'](cash, sources, ast)

    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(work))
        for source in [CASH / 'CashAllocation.lean', FULL / 'FullChoice.lean', COUNT / 'BranchCount.lean',
                       HERE / 'UniverseIdentity.lean']:
            (work / source.name).write_bytes(source.read_bytes())
            result = subprocess.run([args.lean, '-DwarningAsError=true', '-o', source.stem + '.olean',
                                     source.name], cwd=work, env=env, text=True, stdout=subprocess.PIPE)
            if result.returncode:
                raise SystemExit(result.stdout)
        if result.stdout != (HERE / 'axioms.txt').read_text():
            raise SystemExit('Unexpected UniverseIdentity axiom reports:\n' + result.stdout)
        print(result.stdout, end='')


if __name__ == '__main__':
    main()
