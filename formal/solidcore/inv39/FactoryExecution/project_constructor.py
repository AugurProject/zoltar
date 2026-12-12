"""Recompile the existing symbolic constructor proof against the fresh REP."""
import hashlib
import json
import re
from pathlib import Path
import sys

here = Path(__file__).resolve().parent
repo = here.parents[3]
scratch = Path(sys.argv[1])
manifest = json.loads((repo / 'formal/solidcore/inv39-sources.json').read_text())
for row in manifest['modules']:
    module = row['module']
    if not module.startswith('Inv39UniversalGenesis'):
        continue
    source = (repo / row['path']).read_bytes()
    if hashlib.sha256(source).hexdigest() != row['sha256']:
        raise SystemExit(f'Constructor proof source drift: {module}')
    # Its historical aggregate import also exposes unrelated lifecycle results.
    # Install supplies the exact symbols used by the constructor proof.
    source = source.replace(b'import Inv39FullPublicReachable\n', b'import Install\n', 1)
    # Fresh lowering flattens the two redundant wrappers around the empty
    # base-initialization block. Preserve every executable statement.
    if module.endswith(('Core', 'Body')):
        stmt = b'Source.Stmt.' if module.endswith('Core') else b'Stmt.'
        block = re.escape(stmt) + rb'block\s*\['
        source, count = re.subn(block + block + block + rb'\]\]\]', stmt + b'block []', source)
        if count != (2 if module.endswith('Core') else 1):
            raise SystemExit(f'Unexpected empty constructor wrapper count: {module}')
    (scratch / f'{module}.lean').write_bytes(source)
