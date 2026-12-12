"""Rebuild and audit the focused committed-close proof from published sources."""

import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
INV18 = HERE.parent
CORE = INV18.parent
PROOF_ROOTS = {
    'Inv18CommittedClose': {
        'Inv18.CommittedClose.invocation_operands',
        'Inv18.CommittedClose.accounting',
    },
    'Inv18CommittedCloseExamples': {
        'Inv18.CommittedClose.Examples.stored_positive',
        'Inv18.CommittedClose.Examples.empty_book_rejects_output_only',
    },
}


def main():
    public = runpy.run_path(str(INV18 / 'PublicHistory/check.py'))
    inv18 = public['BASE']
    inv54 = runpy.run_path(str(CORE / 'inv54/check.py'))
    close_path = CORE / 'inv20/ClosingRead/Proof.lean'
    close = runpy.run_path(str(close_path.with_name('replay.py')))
    require = inv18['require']
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    require(lean and solc, 'Set LEAN and SOLC or put them on PATH')
    lean, solc = Path(lean).absolute(), Path(solc).absolute()
    require(close['run']([lean, '--version']).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    require(hashlib.sha256(close_path.read_bytes()).hexdigest() ==
            '600245548f0c7bdc5a848aafc4550c4612c92c6bc2d2c54e543554dc3f5ff6a8', 'INV-20 ClosingRead proof differs from baseline 62fe9e7f1b')

    inv18['check_source'](solc)
    public['check_history_source'](solc)
    sources = close['checked_inputs']()
    inv54['check_compiler'](solc, {
        'solidity/' + name if name.startswith('contracts/') else name: source
        for name, source in sources.items()
    })
    published = runpy.run_path(str(CORE / 'inv20/bind_source.py'))
    request = {'language': 'Solidity', 'sources': sources,
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    compiled = json.loads(close['run']([solc, '--standard-json'], input=json.dumps(request)))
    errors = [item['formattedMessage'] for item in compiled.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    published['bind'](sources, compiled['sources'])
    close['bind_extra'](sources, compiled['sources'])
    inv20_source, constants = close['definitions'](sources, published)

    groups = (*inv18['PREREQUISITES'], (INV18, inv18['MODULES']),
              (INV18, ('PublicHistory/PublicHistory',)),
              (CORE / 'inv54', ('ClosingRead/Inv54ClosingRead', 'Finalization/Inv54Finalization')),
              (CORE, ('inv20/Inv20', 'inv28/Inv28', 'inv20/ClosingRead/Proof')),
              (HERE, ('Inv18CommittedClose',)),
              (CORE / 'shared/fixtures', ('TwoBidAuction',)),
              (HERE, ('Inv18CommittedCloseExamples',)))
    with tempfile.TemporaryDirectory(prefix='inv18-committed-close-') as tmp:
        build = Path(tmp)
        env = dict(os.environ, LEAN_PATH=str(build))

        def compile_module(staged):
            output = subprocess.run(
                # Lean 4.36 prints axiom names relative to open namespaces (`choice`); print full names.
                [lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', staged.with_suffix('.olean').name, staged.name],
                cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120,
            )
            require(output.returncode == 0, f'{staged.name}:\n{output.stdout}')
            roots = [line.split()[2] for line in staged.read_text().splitlines()
                     if line.startswith('#print axioms ')]
            reports = inv18['AUDIT'].findall(output.stdout)
            names = [name for name, _ in reports]
            require(len(roots) == len(names) and all(
                name == root or name.endswith('.' + root) for root, name in zip(roots, names)),
                    f'Axiom audit coverage mismatch in {staged.name}:\n{output.stdout}')
            require(PROOF_ROOTS.get(staged.stem, set()) <= set(names),
                    f'Missing committed-close proof roots in {staged.name}')
            for name, axioms in reports:
                require({axiom.strip() for axiom in axioms.split(',') if axiom.strip()} <= inv18['STANDARD_AXIOMS'],
                        f'Unexpected axioms for {name}: {axioms}')
            return len(reports)

        count = 0
        for name, source in (('Inv20Source', inv20_source), ('CloseConstants', constants)):
            staged = build / f'{name}.lean'
            staged.write_text(source)
            count += compile_module(staged)
        for root, modules in groups:
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                shutil.copyfile(source, staged)
                count += compile_module(staged)
        print(f'PASS: focused committed-close replay and {count} axiom audits', flush=True)


if __name__ == '__main__':
    main()
