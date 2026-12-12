"""Check the published INV-54 and INV-18 bindings and rebuild the closing-read proof."""

import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
INV54 = HERE.parent
INV18 = INV54.parent / 'inv18'


def main():
    inv54 = runpy.run_path(str(INV54 / 'check.py'))
    revision = inv54['REVISION']
    history = subprocess.run(
        ['git', 'cat-file', '-e', revision + '^{commit}'], cwd=inv54['REPO'],
        stderr=subprocess.DEVNULL,
    )
    if history.returncode:
        raise SystemExit(f'INV-54 replay requires a Git checkout containing {revision}. '
                         f'From that checkout run: git fetch origin {revision}')
    inv18 = runpy.run_path(str(INV18 / 'check.py'))
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    inv18['require'](lean, 'Set LEAN to Lean 4.36.0 or put it on PATH')
    inv18['require'](solc, 'Set SOLC to native solc 0.8.35+commit.47b9dedd or put it on PATH')
    prefix = subprocess.check_output([lean, '--print-prefix'], text=True).strip()
    lean = Path(prefix) / 'bin' / 'lean'
    solc = Path(solc).absolute()
    version = subprocess.check_output([lean, '--version'], text=True).strip()
    inv18['require'](version.startswith('Lean (version 4.36.0,'), f'Unexpected Lean version: {version}')
    inv54['check_compiler'](solc, inv54['check_sources']())
    inv18['check_source'](solc)

    # The published prerequisite order through PublicView is its import closure
    # plus INV-54 Lifecycle and Composition. RefundRead and Eligible are downstream.
    public_modules = inv18['MODULES'][:inv18['MODULES'].index('PublicView/PublicView') + 1]
    groups = (*inv18['PREREQUISITES'], (INV18, public_modules), (HERE, ('Inv54ClosingRead',)))
    with tempfile.TemporaryDirectory(prefix='inv54-closing-read-') as directory:
        build = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(build))
        for root, modules in groups:
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                shutil.copyfile(source, staged)
                print(f'Checking {source.relative_to(INV54.parent)}', flush=True)
                output = subprocess.run(
                    [lean, '-DwarningAsError=true', '-o', staged.with_suffix('.olean').name, staged.name],
                    cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                )
                print(output.stdout, end='', flush=True)
                output.check_returncode()
                roots = inv54['AUDIT_ROOTS'].get(source.stem, ())
                if source.stem == 'PublicView':
                    roots = ('Inv18.PublicView.fundedRun_eq', 'Inv18.PublicView.represented_preview')
                if root == HERE:
                    roots = (
                        'Inv54.ClosingRead.funded_read',
                        'Inv54.ClosingRead.represented_close_read',
                        'Inv54.ClosingRead.quote_refund_then_position',
                    )
                inv54['check_axioms'](output.stdout, roots)
                for theorem, _ in inv18['AUDIT'].findall(output.stdout):
                    inv54['check_axioms'](output.stdout, (theorem,))
    print('PASS: INV-54 ClosingRead rebuilt from source and audited')


if __name__ == '__main__':
    main()
