"""Compile a suggested edit in isolation and compare its checked declarations."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
# The quality package and every wrapper use the Lean release pinned for the Lake tools.
LEAN_VERSION = (HERE / 'lake_tools/lean-toolchain').read_text().strip().split(':v')[-1]


def require_lean(lean):
    """Return the version banner of `lean`, or raise unless it is the pinned release."""
    version = subprocess.check_output([lean, '--version'], text=True)
    if not version.startswith(f'Lean (version {LEAN_VERSION},'):
        raise ValueError(f'Expected Lean {LEAN_VERSION}, found {version.strip()}')
    return version


def checked_change(source, candidate_text, apply=False, module=None, expected=None):
    source = Path(source).resolve(strict=True)
    original = source.read_bytes()
    if expected is not None and original != expected:
        raise ValueError(f'{source} changed since the edit was prepared')
    candidate = candidate_text.encode('utf-8')
    if original == candidate:
        return
    name = module or source.stem
    if not re.fullmatch(r"[A-Za-z_][A-Za-z_0-9']*(?:\.[A-Za-z_][A-Za-z_0-9']*)*", name):
        raise ValueError(f'Unsupported Lean module name: {name}')
    # Keep resource settings fixed even when the candidate still elaborates.
    limits = rb'\bset_option\s+(?:synthInstance\.)?maxHeartbeats\s+\S+'
    if re.findall(limits, original) != re.findall(limits, candidate):
        raise ValueError('Heartbeat settings changed')
    lean = os.environ.get('LEAN', 'lean')
    require_lean(lean)
    search = [str(Path(p).resolve()) for p in os.environ.get('LEAN_PATH', '').split(os.pathsep) if p]
    with tempfile.TemporaryDirectory(prefix='lean-cleanup-') as tmp:
        work = Path(tmp)
        local = work.joinpath(*name.split('.')).with_suffix('.lean')
        local.parent.mkdir(exist_ok=True, parents=True)
        snapshot = work / 'snapshot.json'
        env = dict(os.environ, LEAN_PATH=os.pathsep.join([tmp, *search]), LEAN_QUALITY_SNAPSHOT=str(snapshot))
        probe = work / 'InspectCandidate.lean'
        probe.write_text(f'import {name}\n' + (HERE / 'AuditModule.lean').read_text() +
                         f'\n#quality_snapshot {name}\n')

        def inspect(data):
            local.write_bytes(data)
            subprocess.run([lean, '-j1', '-s', '131072', '-o', str(local.with_suffix('.olean')), str(local)],
                           cwd=work, env=env, check=True)
            snapshot.unlink(missing_ok=True)
            subprocess.run([lean, '-j1', str(probe)], cwd=work, env=env, check=True)
            return {row['name']: row for row in json.loads(snapshot.read_bytes())}

        before, after = inspect(original), inspect(candidate)
        if before != after:
            changes = sorted(key for key in before.keys() | after.keys() if before.get(key) != after.get(key))
            raise ValueError('Checked declarations or axioms changed: ' + ', '.join(changes[:8]))
    if apply:
        with tempfile.NamedTemporaryFile(dir=source.parent, delete=False) as handle:
            staged = Path(handle.name)
            try:
                handle.write(candidate)
                handle.flush()
                staged.chmod(source.stat().st_mode)
                if source.read_bytes() != original:
                    raise ValueError(f'{source} changed during validation')
                os.replace(staged, source)
            finally:
                staged.unlink(missing_ok=True)
