"""Check source bindings and replay the finalization proof's import closure."""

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
    inv18 = runpy.run_path(str(INV18 / 'check.py'))
    require = inv18['require']
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    require(lean and solc, 'Set LEAN and SOLC to the cached native toolchain paths')
    version = subprocess.check_output([lean, '--version'], text=True)
    require(version.startswith('Lean (version 4.36.0,'), f'Unexpected Lean version: {version}')
    prefix = subprocess.check_output([lean, '--print-prefix'], text=True).strip()
    lean = str(Path(prefix) / 'bin' / 'lean')
    solc = str(Path(solc).absolute())

    inv54['check_compiler'](solc, inv54['check_sources']())
    inv18['check_source'](solc)
    storage = runpy.run_path(str(INV54.parent / 'inv51/Storage/check.py'))
    _, _, layout = storage['compile_current'](solc)
    variables = {field['label']: field for field in layout['storage']}
    bid_type = layout['types'][layout['types'][variables['bids']['type']]['value']]
    bidder, = (field for field in bid_type['members'] if field['label'] == 'bidder')
    definitions = set((HERE / 'Inv54Finalization.lean').read_text().splitlines())
    for name, field, kind in (
        ('withdrawnField', variables['withdrawnCollateral'], 'uint256'),
        ('bidderField', bidder, 'address'),
    ):
        field_type = layout['types'][field['type']]
        require(field_type['label'] == kind, f'Unexpected type for {name}')
        slot = int(field['slot'])
        offset = field['offset'] * 8
        width = int(field_type['numberOfBytes']) * 8
        definition = f'def {name} : Field := ⟨{slot}, {offset}, {width}⟩'
        require(definition in definitions, f'Lean layout mismatch for {name}')

    public = inv18['MODULES'][:inv18['MODULES'].index('PublicView/PublicView') + 1]
    groups = (*inv18['PREREQUISITES'], (INV18, public),
              (INV54, ('ClosingRead/Inv54ClosingRead',)), (HERE, ('Inv54Finalization',)))
    with tempfile.TemporaryDirectory(prefix='inv54-finalization-') as directory:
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
                for theorem, _ in inv18['AUDIT'].findall(output.stdout):
                    inv54['check_axioms'](output.stdout, (theorem,))
                if source.stem == 'Inv54ClosingRead':
                    inv54['check_axioms'](output.stdout, (
                        'Inv54.ClosingRead.quote_refund_then_position',
                    ))
                if root == HERE:
                    inv54['check_axioms'](output.stdout, (
                        'Inv54.Finalization.successful_readback',
                        'Inv54.Finalization.quote_refund_then_position',
                    ))
    print('PASS: INV-54 Finalization rebuilt from source and audited')


if __name__ == '__main__':
    main()
