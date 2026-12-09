"""Propose sources.json entries for the reviewed PR3 migration.

Run from the repository root after the migration's edits are final. Each
changed tracked file under formal/solidcore is listed only when one of these
holds:

* mechanical: its bytes equal the pre-migration bytes after the migration's
  pin substitutions (Lean 4.28.0 to 4.36.0, the Lean commit, the SolidCore
  revisions) and a digest map. The map contains the pairs already proposed for
  other files and the pairs in ``--digest-map`` files (``old new`` per line),
  for example SolidCore source and object digests;
* attested: ``--attest`` files list ``sha256  path`` for reviewed bytes, such
  as the build owner's compiled Lean sources and reviewed driver edits. The
  digest must equal the current file's digest.

Files that satisfy neither rule are reported and left unlisted, so replays that
compare them with a baseline fail closed. The tool never runs Lean or Lake.
``--write`` replaces sources.json; without it the proposal is printed.
"""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
import pr3_reviewed as PR3  # noqa: E402

SUBSTITUTIONS = (
    (b'9af8f8d3dd90bf55065dd08a67a9d03a9bee3b12', b'e35dfa436c3855f16a9ed15d251ec5c640dd4399'),
    (b'c7ac0c7737204e2705d979466b49d6fb3c5f4f4e', b'e35dfa436c3855f16a9ed15d251ec5c640dd4399'),
    (b'7e01a1bf5c70fc6167d49c345d3bf80596e9a79b', b'611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9'),
    (b'lean4:v4.28.0', b'lean4:v4.36.0'),
    (b'4.28.0', b'4.36.0'),
)
# Never proposed: the registry itself and generated or unrelated inventories.
EXCLUDED = ('formal/solidcore/inv-pr3/', 'formal/solidcore/quality/')
DIGEST = re.compile(rb'\b[0-9a-f]{64}\b')


def digest(data):
    return sha256(data).hexdigest()


def git(*args, text=True):
    return subprocess.check_output(['git', *args], text=text)


def read_pairs(paths, columns):
    pairs = {}
    for path in paths:
        for number, line in enumerate(Path(path).read_text(encoding='utf-8').splitlines(), 1):
            if not line.strip():
                continue
            fields = line.split(None, 1) if columns == 'attest' else line.split()
            if len(fields) != 2:
                raise SystemExit(f'{path}:{number}: expected two fields')
            key, value = (fields[1], fields[0]) if columns == 'attest' else fields
            if key in pairs and pairs[key] != value:
                raise SystemExit(f'{path}:{number}: conflicting entry for {key}')
            pairs[key] = value
    return pairs


def mechanical(old, digests):
    data = old
    for before, after in SUBSTITUTIONS:
        data = data.replace(before, after)
    return DIGEST.sub(lambda m: digests.get(m.group(0).decode(), m.group(0).decode()).encode(), data)


def propose(base, attest, digest_map):
    changed = [path for path in git('diff', '--name-only', base, '--', 'formal/solidcore').splitlines()
               if not path.startswith(EXCLUDED) and Path(path).is_file()]
    entries, refused = {}, {}
    digests = dict(digest_map)
    pending = set(changed)
    while True:
        progress = False
        for path in sorted(pending):
            try:
                old = git('cat-file', 'blob', f'{base}:{path}', text=False)
            except subprocess.CalledProcessError:
                refused[path] = 'not present at the base revision'
                pending.discard(path)
                continue
            current = Path(path).read_bytes()
            if attest.get(path) == digest(current):
                reason = 'attested'
            elif mechanical(old, digests) == current:
                reason = 'mechanical'
            else:
                continue
            entries[path] = {'historical': digest(old), 'migrated': digest(current)}
            digests[digest(old)] = digest(current)
            pending.discard(path)
            progress = True
        if not progress:
            break
    for path in pending:
        refused.setdefault(path, 'neither a mechanical pin migration nor attested reviewed bytes')
    stale = sorted(path for path in attest if path not in entries and path not in refused)
    for path in stale:
        refused[path] = 'attested but unchanged or untracked'
    return entries, refused


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--attest', action='append', default=[], type=Path)
    parser.add_argument('--digest-map', action='append', default=[], type=Path)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()
    registry = json.loads(PR3.REGISTRY.read_text(encoding='utf-8'))
    attest = read_pairs(args.attest, 'attest')
    for path, value in attest.items():
        if not PR3._valid_digest(value):
            raise SystemExit(f'Invalid attested digest for {path}')
    entries, refused = propose(registry['base'], attest, read_pairs(args.digest_map, 'map'))
    registry['entries'] = dict(sorted(entries.items()))
    text = json.dumps(registry, indent='\t') + '\n'
    for path, reason in sorted(refused.items()):
        print(f'UNLISTED {path}: {reason}', file=sys.stderr)
    print(f'{len(entries)} listed, {len(refused)} unlisted', file=sys.stderr)
    if args.write:
        PR3.REGISTRY.write_text(text, encoding='utf-8')
        PR3._ENTRIES = None
        PR3.entries()
    else:
        sys.stdout.write(text)


if __name__ == '__main__':
    main()
