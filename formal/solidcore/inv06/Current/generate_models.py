"""Generate the two pinned INV-06 inputs with the published SolidCore frontend."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from check import require
from check_lean import read_model

MODEL_REVISION = '38f48af05b523d5a243ad3d989e5c9ea49d6df85'
HARNESSES = {
    'Inv27Generated': 'contracts/test/statoblast/InvariantMathHarness.sol',
    'Inv32Generated': 'contracts/trading/test/TwoWayConstantProductMathHarness.sol',
}


def generate(repository, solidcore, output, forge, solc):
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=repository, text=True).strip()
    require(revision == MODEL_REVISION, f'Expected model checkout at {MODEL_REVISION}')
    require(not subprocess.check_output(
        ['git', 'status', '--porcelain', '--untracked-files=no', '--', 'solidity/contracts', 'formal/solidcore'],
        cwd=repository,
    ), 'Expected clean pinned Solidity and generator sources')
    require('0.8.35+commit.47b9dedd' in subprocess.check_output([solc, '--version'], text=True),
            'Expected native solc 0.8.35')
    sys.path[:0] = [str(repository / 'formal/solidcore'), str(solidcore / 'prototypes/source'),
                   str(solidcore / 'scripts')]
    from assembly import lower_assembly
    from check_contracts import order_bases, preserve_numeric_call_types, read_ast
    from project import project
    from solc_ast_to_lean_source import render_module

    sources = {}
    with TemporaryDirectory(prefix='inv06-models-') as tmp:
        flat = Path(tmp) / 'Flat.sol'
        for module, key in HARNESSES.items():
            name = Path(key).stem
            root = repository / 'solidity'
            subprocess.run([forge, 'flatten', '--root', root, '-j', '1', root / key, '-o', flat],
                           cwd=root, env={**os.environ, 'FOUNDRY_SOLC': solc, 'FOUNDRY_OFFLINE': 'true'},
                           check=True)
            text = flat.read_text()
            try:
                ast = read_ast(solc, {'Flat.sol': text})['Flat.sol']
            except ValueError as exc:
                if 'Definition of base has to precede' not in str(exc):
                    raise
                ast = read_ast(solc, {'Flat.sol': order_bases(text, solc)})['Flat.sol']
            selected, _ = preserve_numeric_call_types(project(ast, name))
            namespace = f'SolidCore.Solidity.{module}'
            code = render_module(lower_assembly(selected), key, name, namespace, True,
                                 analyzed_solc_028=False)
            source = Path(tmp) / f'{module}.lean'
            source.write_text('import SolidCore.Solidity.Checked\n' + code + f"""
#eval match SolidCore.Solidity.TypeCheck.CheckedInput.contract {namespace}.importedSourceUnit {json.dumps(name)} with
      | .ok contract => if (contract.program.constructorFunctionFor? contract.decl).isSome then "PASS" else "FAIL constructor translation"
      | .error e => "FAIL " ++ reprStr e
""")
            sources[module] = read_model(module, source)
            flat.unlink()

    output.mkdir(parents=True)
    for module, data in sources.items():
        (output / f'{module}.lean').write_bytes(data)


def executable(name):
    path = shutil.which(name)
    require(path, f'Executable not found: {name}')
    return str(Path(path).absolute())


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('repository', type=Path, help='clean Zoltar checkout at the pinned model revision')
    parser.add_argument('solidcore', type=Path, help='patched SolidCore checkout')
    parser.add_argument('output', type=Path, help='new directory for both generated sources')
    parser.add_argument('--forge', default='forge')
    parser.add_argument('--solc', default='solc-0.8.35')
    args = parser.parse_args()
    generate(args.repository.resolve(), args.solidcore.resolve(), args.output,
             executable(args.forge), executable(args.solc))
