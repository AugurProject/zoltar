"""Rebuild exactly the imported helpers that depend on the freshly lowered REP model."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

repo = Path(__file__).resolve().parents[4]
root = repo / 'formal/solidcore'
manifest = json.loads((root / 'inv39-sources.json').read_text())
rows = {r['module']: r for r in manifest['modules']}
cache, scratch, lean = (Path(arg) for arg in sys.argv[1:])
changed = {}
if os.environ.get('INV39_CURRENT_CACHE'):
    # Source equality alone does not authenticate an olean. Compiles are reused
    # only through the shared compile cache (formal/solidcore/inv-pr3/lean_cache.py).
    raise SystemExit('INV39_CURRENT_CACHE is no longer supported: install the shared compile '
                     'cache front end as `lean` and set LEAN_CACHE_STORE instead')

def visit(name):
    if name in changed:
        return changed[name]
    row = rows[name]
    cached = cache / f'{name}.lean'
    data = cached.read_bytes()
    if hashlib.sha256(data).hexdigest() != row['sha256']:
        raise SystemExit(f'Source hash mismatch in trusted baseline cache: {name}')
    if row['path'] and data != (repo / row['path']).read_bytes():
        raise SystemExit(f'Repository helper source drift: {name}')
    dependencies = [dep for line in data.decode().splitlines() if line.startswith('import ')
                    for dep in line.split()[1:] if dep in rows]
    rebuilt = [visit(dep) for dep in dependencies]
    fresh = name == 'Inv39Generated' or any(rebuilt)
    changed[name] = fresh
    if fresh:
        if name == 'Inv39Generated':
            data = (scratch / 'FreshRep.lean').read_bytes()
        source = scratch / f'{name}.lean'
        source.write_bytes(data)
        print(f'Build against current REP: {name}', flush=True)
        subprocess.run([lean, '--root=' + str(scratch), '-s', '131072', '-o',
                        source.with_suffix('.olean'), source], check=True, env=os.environ)
    elif not cached.with_suffix('.olean').is_file():
        raise SystemExit(f'Missing compiled helper: {name}')
    return fresh

for name in ['Inv39MappingLayout', 'Inv39Ledger', 'Inv39InitBinding']:
    visit(name)
print(f'Validated {len(changed)} helper inputs. Current REP closure: {sum(changed.values())} built.')
