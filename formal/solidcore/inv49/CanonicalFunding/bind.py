"""Bind the source projection to the exact baseline Solidity and catalogue."""
from pathlib import Path
import subprocess
import sys

BASELINE = '9bcb2702dee5b683ab04250892af9cac414307cd'
repo = Path(sys.argv[1])


def git(*args):
    return subprocess.check_output(['git', *args], cwd=repo)


paths = git('ls-tree', '-r', '-z', '--name-only', BASELINE, '--', 'solidity/contracts/')
pinned = {p.decode() for p in paths.split(b'\0') if p.endswith(b'.sol')}
actual = {p.relative_to(repo).as_posix() for p in (repo / 'solidity/contracts').rglob('*.sol')}
if actual != pinned:
    raise SystemExit('Solidity source paths differ from the canonical funding baseline')
for name in sorted(pinned | {'docs/reference/invariants.html'}):
    if (repo / name).read_bytes() != git('show', f'{BASELINE}:{name}'):
        raise SystemExit(f'Canonical funding source drift: {name}')
print(f'Bound canonical funding Solidity, including persistent map and frozen history, to {BASELINE}')
