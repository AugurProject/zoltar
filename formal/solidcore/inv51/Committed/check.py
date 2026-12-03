"""Replay the committed INV-51 proof and its source correspondence."""

import importlib.util
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent
BASELINE = 'b8b97173aabe5a6192a67d8cc8a50ea9bbad5c56'
THEOREMS = (
    'Inv51.Refresh.refreshWrites_eq',
    'Inv51.Refresh.rotateWrites_eq',
    'Inv51.Insertion.insert_refines',
    'Inv51.Insertion.submit_refines',
    *(f'Inv51.Committed.{name}' for name in (
        'preimage_eq_iff', 'nodes_bids_distinct', 'separation_of_addresses',
        'balanceWrites_eq', 'insertWrites_iff', 'Admission.toSubmit', 'CommittedHistory.toHistory',
        'packedCaches_of_rep', 'packed_leaf_height', 'packedInorder_of_rep', 'catalogue_of_committed',
        'catalogue_of_digest_history',
    )),
)


def main():
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location('insertion_check', PARENT / 'Insertion' / 'check.py')
    insertion = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(insertion)
    base = insertion.load('base_check', PARENT / 'check.py')
    frame = insertion.load('frame_check', PARENT / 'Frame' / 'check.py')
    storage = insertion.load('storage_check', PARENT / 'Storage' / 'check.py')
    lean = os.environ.get('LEAN', 'lean')
    solc = os.environ.get('SOLC_035', 'solc')
    base.require('version 4.28.0,' in subprocess.check_output([lean, '--version'], text=True),
                 'Expected Lean 4.28.0')

    base.REVISION = frame.base.REVISION = BASELINE
    base.source_check(solc)
    frame.source_check(solc)
    source, ast, layout = storage.compile_current(solc)
    storage.check_bodies(source, ast)
    storage.check_layout(layout)
    insertion.check_layout(layout, base.require)

    files = [PARENT / f'Inv51{name}.lean' for name in base.MODULES if name != 'Checked']
    files += [PARENT / 'Storage' / f'{name}.lean' for name in storage.MODULES]
    files += [PARENT / 'Frame' / 'Inv51Frame.lean']
    files += [PARENT / 'Insertion' / f'Inv51Insertion{name}.lean' for name in insertion.MODULES]
    files += [PARENT / 'Refresh' / 'Inv51RefreshTrace.lean']
    files += [HERE / name for name in ('Inv51Preimages.lean', 'Inv51Committed.lean')]
    with tempfile.TemporaryDirectory(prefix='inv51-committed-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for file in files:
            source = file.read_text()
            base.require(not re.search(r'\b(sorry|admit|axiom)\b', source),
                         f'Proof hole in {file.name}')
            if file.parent != HERE:
                pinned = subprocess.check_output(
                    ['git', 'show', f'{BASELINE}:{file.relative_to(base.REPO).as_posix()}'],
                    cwd=base.REPO)
                base.require(file.read_bytes() == pinned, f'Dependency differs from baseline: {file}')
            (work / file.name).write_text(source)
            subprocess.run([lean, '-o', file.with_suffix('.olean').name, file.name],
                           cwd=work, env=env, check=True)
        (work / 'Audit.lean').write_text('import Inv51Committed\n' +
                                       ''.join(f'#print axioms {name}\n' for name in THEOREMS))
        output = subprocess.check_output([lean, 'Audit.lean'], cwd=work, env=env, text=True)
        for name in THEOREMS:
            match = re.search(
                rf"'{re.escape(name)}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
                output)
            base.require(match is not None, f'Missing dependency audit for {name}')
            used = set((match[1] or '').split(', ')) - {''}
            base.require(used <= base.AXIOMS, f'Unexpected dependencies for {name}: {used - base.AXIOMS}')
    print(f'PASS: {len(files)} Lean source modules and {len(THEOREMS)} axiom audits')


if __name__ == '__main__':
    main()
