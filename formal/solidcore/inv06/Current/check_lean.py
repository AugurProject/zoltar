"""Prepare the pinned INV-06 proof import cache or check the boundary against it."""

import argparse
from hashlib import sha256
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from check import HERE, PUBLISHED, REPO, git, require
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

MODELS = {
    'Inv27Generated': '32ea02e75462d9c70f384baf12963f3baa6730d83c5b8b0d42c739513ca7fbe7',
    'Inv32Generated': '0a1477df4ed513ea75dd46168e43b988174cedfb2ed8a09649e2a483cef0734f',
}
# The supported cache exports Inv03Expressions.mulWord for a later proof.
CACHE_SUPPORT = '1e43390f350cbf51a19cb5f1ca16e3d922c1a4ef'


def proof_sources(models):
    paths = git('ls-tree', '-r', '--name-only', PUBLISHED, '--',
                *(f'formal/solidcore/inv{number}' for number in ('03', '04', '05', '06', '32')))
    published = {p.stem: str(p) for line in paths.decode().splitlines()
                 if (p := Path(line)).suffix == '.lean'}
    sources = {}
    seen = set()

    def include(module):
        if module in seen or module == 'Lean' or module.startswith(('SolidCore.', 'Mathlib.', 'Std.')):
            return
        seen.add(module)
        if module in models:
            data = models[module]
        else:
            require(module in published, f'Unresolved proof import: {module}')
            revision = CACHE_SUPPORT if module == 'Inv03Expressions' else PUBLISHED
            data = PR3.build_bytes(published[module], git('show', f'{revision}:{published[module]}'), REPO)
        for line in data.decode().splitlines():
            if line.startswith('import '):
                for imported in line.split()[1:]:
                    include(imported)
        sources[module] = data

    include('Inv06Proved')
    require(MODELS.keys() <= sources.keys(), 'Expected both generated models in the proof closure')
    return sources


def read_model(module, path):
    data = path.read_bytes()
    require(sha256(data).hexdigest() == MODELS[module], f'Generated model drift: {module}')
    return data


def compile_module(lean, module, work, search_paths=()):
    env = {**os.environ, 'LEAN_PATH': os.pathsep.join(
        filter(None, [str(work), *map(str, search_paths), os.environ.get('LEAN_PATH')]))}
    print(f'Checking {module}', flush=True)
    subprocess.run([lean, '-s', '131072', '-o', f'{module}.olean', f'{module}.lean'],
                   cwd=work, env=env, check=True)


def prepare(cache, lean, model_paths):
    require(not cache.exists() and not cache.is_symlink(),
            f'Cache already exists: {cache}. Choose a fresh output directory.')
    models = {module: read_model(module, path)
              for module, path in zip(MODELS, model_paths, strict=True)}
    sources = proof_sources(models)
    cache.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix='.inv06-cache-', dir=cache.parent) as tmp:
        work = Path(tmp) / 'proof-cache'
        work.mkdir()
        for module, data in sources.items():
            (work / f'{module}.lean').write_bytes(data)
            if module != 'Inv06Proved':
                compile_module(lean, module, work)
        work.rename(cache)
    print(f'Retained {len(sources) - 1} compiled INV-06 imports in {cache}')


def verify_proof_sources(cache, models):
    sources = proof_sources(models)
    for module, expected in sources.items():
        data = (cache / f'{module}.lean').read_bytes()
        if module == 'Inv03Expressions' and data != expected:
            expected = PR3.build_bytes(f'formal/solidcore/inv03/{module}.lean',
                                       git('show', f'{PUBLISHED}:formal/solidcore/inv03/{module}.lean'), REPO)
        require(data == expected, f'Proof source drift: {module}')
        if module != 'Inv06Proved':
            require((cache / f'{module}.olean').is_file(), f'Missing proof object: {module}')
    return sources['Inv06Proved']


def main(cache, lean, model_paths=None):
    executable = shutil.which(lean)
    require(executable, f'Lean executable not found: {lean}')
    lean = Path(executable).absolute()
    version = subprocess.check_output([lean, '--version'], text=True).strip()
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0, got {version}')
    cache = cache.absolute()
    if model_paths is not None:
        prepare(cache, lean, model_paths)
        return
    sources = {module: read_model(module, cache / f'{module}.lean') for module in MODELS}
    sources['Inv06Proved'] = verify_proof_sources(cache, sources)
    sources['Boundary'] = (HERE / 'Boundary.lean').read_bytes()

    with TemporaryDirectory(prefix='inv06-lean-') as tmp:
        work = Path(tmp)
        for module, data in sources.items():
            (work / f'{module}.lean').write_bytes(data)
            compile_module(lean, module, work, (cache,))
            if module in MODELS:
                cached = (cache / f'{module}.olean').read_bytes()
                fresh = (work / f'{module}.olean').read_bytes()
                require(fresh == cached, f'Rebuilt model object differs from cache: {module}')
    print('INV-06 boundary and transitive axiom audit passed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cache', type=Path, help='directory for staged Lean sources and compiled proof imports')
    parser.add_argument('--lean', default='lean')
    parser.add_argument('--prepare-from', nargs=2, type=Path, metavar=('INV27_MODEL', 'INV32_MODEL'),
                        help='create a fresh cache from the two generated model source files')
    args = parser.parse_args()
    main(args.cache, args.lean, args.prepare_from)
