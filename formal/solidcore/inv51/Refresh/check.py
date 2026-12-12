"""Replay only the production refresh and rotation write bridge."""

import importlib.util
import os
from pathlib import Path
import re
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent
BASELINE = 'f0c26b3d710af1ef98b4db5c20e25cb8ee9eca1f'
THEOREMS = (
    'refreshWrites_prestate', 'refreshWrites_eq', 'rotateWrites_eq',
    'refreshWrites_rep', 'rotation_cache_reads', 'rotateWrites_left_rep',
    'rotateWrites_right_rep',
)


def main():
    spec = importlib.util.spec_from_file_location('storage_check', PARENT / 'Storage' / 'check.py')
    storage = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(storage)
    lean = os.environ.get('LEAN', 'lean')
    solc = os.environ.get('SOLC_035', 'solc')
    storage.require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True),
                    'Expected Lean 4.36.0')

    pending = [storage.ENTRY]
    seen = set()
    while pending:
        path = pending.pop()
        if path in seen:
            continue
        seen.add(path)
        source = (storage.REPO / path).read_bytes()
        pinned = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=storage.REPO)
        storage.require(PR3.matches(path, pinned, source), f'Source differs from {BASELINE}: {path}')
        for dependency in storage.IMPORT.findall(source.decode()):
            pending.append((storage.REPO / Path(path).parent / dependency).resolve()
                           .relative_to(storage.REPO).as_posix())
    source, ast, layout = storage.compile_current(solc)
    storage.check_layout(layout)
    storage.check_bodies(source, ast)
    print('PASS: pinned auction source, packed layout and ordered statements', flush=True)

    files = [PARENT / f'Inv51{name}.lean' for name in
             ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored')]
    files += [PARENT / 'Storage' / f'{name}.lean' for name in storage.MODULES]
    files += [PARENT / 'Insertion' / 'Inv51InsertionTree.lean', HERE / 'Inv51RefreshTrace.lean']
    with tempfile.TemporaryDirectory(prefix='inv51-refresh-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for file in files:
            source = file.read_text()
            storage.require(not re.search(r'\b(sorry|admit|axiom)\b', source),
                            f'Proof hole in {file.name}')
            (work / file.name).write_text(source)
            subprocess.run([lean, '-o', file.with_suffix('.olean').name, file.name],
                           cwd=work, env=env, check=True)
        names = [f'Inv51.Refresh.{name}' for name in THEOREMS]
        (work / 'Audit.lean').write_text(
            'import Inv51RefreshTrace\n' + ''.join(f'#print axioms {name}\n' for name in names))
        output = subprocess.check_output([lean, 'Audit.lean'], cwd=work, env=env, text=True)
        for name in names:
            match = re.search(
                rf"'{re.escape(name)}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
                output)
            storage.require(match is not None, f'Missing axiom audit for {name}')
            used = set((match[1] or '').split(', ')) - {''}
            storage.require(used <= {'propext', 'Classical.choice', 'Quot.sound'},
                            f'Unexpected axioms for {name}: {used}')
    print(f'PASS: refresh write bridge and {len(THEOREMS)} axiom audits')


if __name__ == '__main__':
    main()
