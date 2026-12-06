"""Validate the pinned source correspondence and build the insertion proofs from source."""

import importlib.util
import os
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
PARENT = HERE.parent


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


MODULES = ('Tree', 'Run', 'Submit', 'History')
AUDIT = (
    'refresh_rep', 'rotate_left_rep', 'rotate_right_rep', 'balance_rep',
    'Insert.outside', 'insert_refines', 'start_leaf', 'submit_refines',
    'neutral_refines', 'history_refines', 'catalogue_of_history',
)


def check_layout(layout, require):
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}
    bid_type = types[types[fields['bids']['type']]['value']]
    bid_fields = {field['label']: field for field in bid_type['members']}

    def position(field):
        return int(field['slot']), field['offset'] * 8, int(types[field['type']]['numberOfBytes']) * 8

    require(position(fields['bidCount']) == (8, 0, 256), 'Unexpected counter word')
    require(position(fields['root']) == (18, 0, 96), 'Unexpected packed root')
    require({name: position(field) for name, field in bid_fields.items()} == {
        'bidder': (0, 0, 160), 'settled': (0, 160, 8), 'feesRemoved': (0, 168, 8),
        'lots': (1, 0, 256), 'minimumAttoRepPerLot': (2, 0, 256),
    }, 'Unexpected bid header or payload layout')
    source = (HERE / 'Inv51InsertionSubmit.lean').read_text().splitlines()
    for declaration in (
        'def countCell : Word := 8',
        'def rootCell : Word := 18',
        'def rootField : Field := ⟨0, 0, 96⟩',
        'def bidHeader : Field := ⟨0, 0, 176⟩',
    ):
        require(declaration in source, f'Lean layout mismatch for {declaration}')


def check_axioms(base, lean, work, env):
    names = [f'Inv51.Insertion.{name}' for name in AUDIT]
    (work / 'Audit.lean').write_text(
        'import Inv51InsertionHistory\n' + ''.join(f'#print axioms {name}\n' for name in names)
    )
    output = subprocess.check_output([lean, 'Audit.lean'], cwd=work, env=env, text=True)
    for name in names:
        match = re.search(
            rf"'{re.escape(name)}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
            output,
        )
        base.require(match is not None, f'Missing axiom audit for {name}')
        used = set((match[1] or '').split(', ')) - {''}
        base.require(used <= base.AXIOMS, f'Unexpected axioms for {name}: {used - base.AXIOMS}')


def main():
    base = load('inv51_parent_check', PARENT / 'check.py')
    frame = load('inv51_frame_check', PARENT / 'Frame' / 'check.py')
    storage = load('inv51_storage_check', PARENT / 'Storage' / 'check.py')
    lean = os.environ.get('LEAN', 'lean')
    solc = os.environ.get('SOLC_035', 'solc')
    base.source_check(solc)
    frame.source_check(solc)
    source, ast, layout = storage.compile_current(solc)
    storage.check_bodies(source, ast)
    storage.check_layout(layout)
    check_layout(layout, base.require)
    base.require('version 4.36.0,' in subprocess.check_output([lean, '--version'], text=True),
                 'Expected Lean 4.36.0')
    files = [PARENT / f'Inv51{name}.lean' for name in base.MODULES]
    files += [PARENT / 'Storage' / f'{name}.lean' for name in storage.MODULES]
    files += [PARENT / 'Frame' / 'Inv51Frame.lean']
    files += [HERE / f'Inv51Insertion{name}.lean' for name in MODULES]
    with tempfile.TemporaryDirectory(prefix='inv51-insertion-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for file in files:
            text = file.read_text()
            base.require(not re.search(r'\b(sorry|admit|axiom)\b', text), f'Proof hole in {file.name}')
            (work / file.name).write_text(text)
            subprocess.run([lean, '-o', file.with_suffix('.olean').name, file.name],
                           cwd=work, env=env, check=True)
        check_axioms(base, lean, work, env)
    print(f'PASS: {len(MODULES)} insertion modules and {len(AUDIT)} theorem axiom audits')


if __name__ == '__main__':
    main()
