"""Compile the INV-03 certificate and its proof imports from pinned models."""

import argparse
from graphlib import TopologicalSorter
from hashlib import sha256
import os
from pathlib import Path
from shutil import which
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
SOLIDCORE = HERE.parents[1]
EXTERNAL_IMPORTS = ('SolidCore.', 'Mathlib.', 'Std.')
MODEL_HASHES = {
    'Inv27Generated': '32ea02e75462d9c70f384baf12963f3baa6730d83c5b8b0d42c739513ca7fbe7',
    'Inv32Generated': '0a1477df4ed513ea75dd46168e43b988174cedfb2ed8a09649e2a483cef0734f',
}


def check(models, lean):
    executable = which(lean)
    if executable is None:
        raise SystemExit(f'Lean executable not found: {lean}')
    lean = Path(executable).absolute()
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith('Lean (version 4.36.0,'):
        raise SystemExit(f'Expected Lean 4.36.0, got {version.strip()}')
    roots = [HERE, HERE.parent, SOLIDCORE / 'inv32']
    sources = {path.stem: path.read_bytes() for root in roots for path in root.glob('*.lean')}
    for module, digest in MODEL_HASHES.items():
        path = models / f'{module}.lean'
        data = path.read_bytes()
        if sha256(data).hexdigest() != digest:
            raise SystemExit(f'Generated input differs from published proof cache: {path}')
        sources[module] = data

    graph = TopologicalSorter()

    def include(module):
        if module in included:
            return
        if module not in sources:
            if module == 'Lean' or module.startswith(EXTERNAL_IMPORTS):
                return
            raise SystemExit(f'Unresolved proof import: {module}')
        included.add(module)
        imports = [dep for line in sources[module].decode().splitlines() if line.startswith('import ')
                   for dep in line.split()[1:]]
        graph.add(module, *(dep for dep in imports if dep in sources))
        for dep in imports:
            include(dep)

    included = set()
    include('Current')
    with TemporaryDirectory(prefix='inv03-lean-') as tmp:
        env = {**os.environ, 'LEAN_PATH': os.pathsep.join(
            filter(None, [tmp, os.environ.get('LEAN_PATH')]))}
        for module in graph.static_order():
            print(module, flush=True)
            source = Path(tmp) / f'{module}.lean'
            source.write_bytes(sources[module])
            subprocess.run([lean, '-s', '131072', '-o', f'{module}.olean', source.name],
                           cwd=tmp, env=env, check=True)
    print('INV-03 certificate and transitive axiom audit passed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('models', type=Path, help='directory containing the two pinned generated Lean inputs')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    check(args.models, args.lean)
