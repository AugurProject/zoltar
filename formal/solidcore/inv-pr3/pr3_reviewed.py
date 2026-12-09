"""Authenticate proof inputs across the reviewed SolidCore PR3 / Lean 4.36.0 migration.

Many replays authenticate current proof and driver files by byte equality with
a historical Zoltar revision. The migration to DarkFlorist/solidity-lean
e35dfa436c3855f16a9ed15d251ec5c640dd4399 and Lean 4.36.0 changes some of those
files. ``sources.json`` lists each changed file with two exact SHA-256 digests:
its bytes before the migration (``historical``) and its reviewed bytes after the
migration (``migrated``).

The rules are exact and fail closed:

* An unlisted path authenticates only when the current bytes equal the
  historical bytes. Solidity sources, the invariant catalogue and other
  evidence replayed at a baseline are never listed, so their equality checks
  are unchanged.
* A listed path authenticates only when the historical bytes have the listed
  historical digest and the current bytes have the listed migrated digest.
  Unmigrated bytes are rejected, so a replay never mixes the two snapshots.
* ``build_bytes`` gives a replay that compiles or runs archived sources the
  reviewed migrated bytes in place of an archived file whose bytes have the
  listed historical digest, after checking the current file's migrated digest.
  Other archived files are returned unchanged.
* ``historical_source`` gives a replay pinned before a reviewed pre-migration
  proof refactor the exact historical proof it authenticated, instead of the
  refactored current file, when ``historical.json`` lists that exact blob. The
  current file must still be exactly its base bytes or their reviewed
  migration, so any other change still fails.
"""

from hashlib import sha256
import json
from pathlib import Path
import subprocess

HERE = Path(__file__).resolve().parent
REGISTRY = HERE / 'sources.json'
LINEAGE = HERE / 'lineage.json'
HISTORICAL = HERE / 'historical.json'
LINEAGE_KINDS = {'documentation', 'compiler-pin', 'proof-refactor', 'pin-refresh', 'checker-extension',
                 'added-after-baseline'}
PREFIX = 'formal/solidcore/'
# Evidence that replays intentionally pin at a baseline. Never migrated here.
EVIDENCE_PREFIXES = ('solidity/', 'docs/')
DIGEST_LENGTH = 64


def digest(data):
    return sha256(data).hexdigest()


def _valid_digest(value):
    return isinstance(value, str) and len(value) == DIGEST_LENGTH and all(c in '0123456789abcdef' for c in value)


def load(registry=None):
    """Return the validated path -> (historical, migrated) map."""
    registry = Path(registry or REGISTRY)
    data = json.loads(registry.read_text(encoding='utf-8'))
    if (data.get('schema') != 1 or not isinstance(data.get('entries'), dict)
            or not (isinstance(data.get('base'), str) and len(data['base']) == 40)):
        raise SystemExit(f'{registry}: unsupported migration registry')
    entries = {}
    for path, row in data['entries'].items():
        relative = Path(path)
        if (not path.startswith(PREFIX) or path.startswith(EVIDENCE_PREFIXES) or relative.is_absolute()
                or '..' in relative.parts or relative.as_posix() != path):
            raise SystemExit(f'{registry}: path outside the migrated proof tree: {path}')
        if set(row) != {'historical', 'migrated'}:
            raise SystemExit(f'{registry}: malformed entry: {path}')
        old, new = row['historical'], row['migrated']
        if not (_valid_digest(old) and _valid_digest(new)) or old == new:
            raise SystemExit(f'{registry}: invalid digests: {path}')
        entries[path] = (old, new)
    return entries


def _check_path(source, path):
    relative = Path(path)
    if (not isinstance(path, str) or not path.startswith(PREFIX) or path.startswith(EVIDENCE_PREFIXES)
            or relative.is_absolute() or '..' in relative.parts or relative.as_posix() != path):
        raise SystemExit(f'{source}: path outside the migrated proof tree: {path}')


def load_lineage(lineage=None):
    """Return path -> {historical digest or None: base digest} for reviewed pre-migration history.

    Each entry bridges one exact older blob of a proof or driver file, which a
    historical replay pins, to its exact bytes at the registry base. ``None``
    marks a file added after a replay baseline. The reviewed migration then
    applies on top of the base bytes.
    """
    lineage = Path(lineage or LINEAGE)
    if not lineage.exists():
        return {}
    data = json.loads(lineage.read_text(encoding='utf-8'))
    if data.get('schema') != 1 or not isinstance(data.get('entries'), list):
        raise SystemExit(f'{lineage}: unsupported lineage registry')
    result = {}
    for row in data['entries']:
        if set(row) != {'path', 'historical', 'base', 'kind', 'commits', 'revisions', 'reason'}:
            raise SystemExit(f'{lineage}: malformed entry: {row.get("path")}')
        path, old, new, kind = row['path'], row['historical'], row['base'], row['kind']
        _check_path(lineage, path)
        if kind not in LINEAGE_KINDS or not _valid_digest(new) or old == new \
                or (old is None) != (kind == 'added-after-baseline') or (old is not None and not _valid_digest(old)):
            raise SystemExit(f'{lineage}: invalid entry: {path}')
        if not (row['commits'] and row['revisions'] and row['reason'].strip()):
            raise SystemExit(f'{lineage}: entry lacks provenance: {path}')
        if old in result.setdefault(path, {}):
            raise SystemExit(f'{lineage}: duplicate entry: {path}')
        result[path][old] = new
    return result


def load_historical(historical=None):
    """Return (path, historical digest) -> entry for reviewed historical sources.

    Each entry names one exact historical blob of a proof file that replays
    pinned before a later pre-migration refactor still compile, the commits of
    that refactor, the revisions that pin the blob, and the current file's
    exact base digest. ``ported`` is either None (the blob compiles as is) or
    the digest of a separately reviewed port in ``historical/<digest>.lean``.
    """
    historical = Path(historical or HISTORICAL)
    if not historical.exists():
        return {}
    data = json.loads(historical.read_text(encoding='utf-8'))
    if data.get('schema') != 1 or not isinstance(data.get('entries'), list):
        raise SystemExit(f'{historical}: unsupported historical registry')
    result = {}
    for row in data['entries']:
        if set(row) != {'path', 'historical', 'current', 'introduced', 'commits', 'revisions', 'ported', 'reason'}:
            raise SystemExit(f'{historical}: malformed entry: {row.get("path")}')
        path = row['path']
        _check_path(historical, path)
        if not (_valid_digest(row['historical']) and _valid_digest(row['current'])) \
                or row['historical'] == row['current'] \
                or not (row['ported'] is None or (_valid_digest(row['ported']) and row['ported'] != row['historical'])):
            raise SystemExit(f'{historical}: invalid digests: {path}')
        if not (row['commits'] and row['revisions'] and row['introduced'] and row['reason'].strip()):
            raise SystemExit(f'{historical}: entry lacks provenance: {path}')
        key = (path, row['historical'])
        if key in result:
            raise SystemExit(f'{historical}: duplicate entry: {path}')
        result[key] = row
    return result


_ENTRIES = None
_BASE = None
_LINEAGE = None
_HISTORICAL = None


def historical_entries():
    global _HISTORICAL
    if _HISTORICAL is None:
        _HISTORICAL = load_historical()
    return _HISTORICAL


def historical_source(path, historical, current, repo=None):
    """Bytes to compile for a pinned historical proof, or None if none is reviewed.

    Applies only when ``historical.json`` lists this path with exactly these
    historical bytes. The current file must then have the listed base digest
    or its reviewed migration; any other current bytes fail closed. Returns the
    historical bytes, or the reviewed port when the entry lists one.
    """
    relative = normalize(path, repo)
    row = historical_entries().get((relative, digest(historical)))
    if row is None:
        return None
    if digest(current) != expected_current(relative, row['current']):
        raise SystemExit(f'Changed reviewed historical source: {relative}')
    if row['ported'] is None:
        return historical
    port = (HISTORICAL.parent / 'historical' / f'{row["ported"]}.lean').read_bytes()
    if digest(port) != row['ported']:
        raise SystemExit(f'Reviewed historical port changed: {relative}')
    return port


def lineage():
    global _LINEAGE
    if _LINEAGE is None:
        _LINEAGE = load_lineage()
    return _LINEAGE


def expected_current(relative, base_digest):
    """Current digest required for a file whose pre-migration bytes have base_digest."""
    row = entries().get(relative)
    return row[1] if row and row[0] == base_digest else base_digest


def _lineage_match(relative, historical, current):
    bridge = lineage().get(relative, {})
    key = None if historical is None else digest(historical)
    return key in bridge and digest(current) == expected_current(relative, bridge[key])


def entries():
    global _ENTRIES, _BASE
    if _ENTRIES is None:
        _ENTRIES = load()
        _BASE = json.loads(REGISTRY.read_text(encoding='utf-8'))['base']
    return _ENTRIES


def base():
    """Pre-migration Zoltar commit whose bytes have the listed historical digests."""
    entries()
    return _BASE


def normalize(path, repo=None):
    path = Path(path)
    if path.is_absolute():
        if repo is None:
            raise SystemExit(f'Relative repository path required: {path}')
        path = path.resolve().relative_to(Path(repo).resolve())
    return path.as_posix()


def matches(path, historical, current, repo=None, inner=None):
    """Return whether current bytes authenticate against the historical bytes of path.

    ``inner(historical, candidate)`` replaces byte equality for a replay with its
    own audited comparison. For a listed path it is applied to the
    pre-migration bytes at the registry base, which must have the listed
    historical digest, and the current bytes must have the migrated digest.
    """
    relative = normalize(path, repo)
    row = entries().get(relative)
    if (row is None or digest(historical) != row[0]) and _lineage_match(relative, historical, current):
        return True
    if row is None:
        return inner(historical, current) if inner else current == historical
    old, new = row
    if digest(current) != new:
        return False
    if inner is None:
        return digest(historical) == old
    if repo is None:
        raise SystemExit(f'Repository required for an audited comparison: {relative}')
    previous = historical_blob(repo, base(), relative)
    return digest(previous) == old and bool(inner(historical, previous))


def pin_matches(path, pinned_digest, current, repo=None):
    """Return whether current bytes satisfy a recorded SHA-256 pin of path.

    The pin authenticates when it is the current digest, when it is the listed
    pre-migration digest and the current bytes are the listed migrated bytes, or
    when it is an older blob that a lineage entry bridges to the current bytes.
    """
    relative = normalize(path, repo)
    actual = digest(current)
    if actual == pinned_digest:
        return True
    row = entries().get(relative)
    if row is not None and row[0] == pinned_digest and actual == row[1]:
        return True
    bridge = lineage().get(relative, {})
    return pinned_digest in bridge and actual == expected_current(relative, bridge[pinned_digest])


def check_pin_file(repo, pin_file):
    """``sha256sum --check`` over a ``DIGEST  PATH`` file, with reviewed migration and lineage."""
    failed = []
    for line in Path(pin_file).read_text(encoding='utf-8').splitlines():
        pinned_digest, path = line.split('  ', 1)
        current = Path(repo) / path
        if not (_valid_digest(pinned_digest) and current.is_file()
                and pin_matches(path, pinned_digest, current.read_bytes())):
            failed.append(path)
    if failed:
        raise SystemExit(f'{pin_file}: pins do not match: ' + ', '.join(failed))
    print(f'{pin_file}: all pins match')


def require_match(path, historical, current, message=None, repo=None):
    if not matches(path, historical, current, repo):
        raise SystemExit(message or f'Input differs from its pinned historical or reviewed migrated bytes: {path}')


def historical_blob(repo, revision, path):
    return subprocess.check_output(['git', 'cat-file', 'blob', f'{revision}:{normalize(path, repo)}'], cwd=repo,
                                   stderr=subprocess.DEVNULL)


def check_file(repo, revision, path, message=None):
    """Authenticate the current file at path against its bytes at revision."""
    relative = normalize(path, repo)
    current = (Path(repo) / relative).read_bytes()
    require_match(relative, historical_blob(repo, revision, relative), current, message)
    return current


def drift(repo, revision, pathspecs):
    """Return the repository paths ``git diff --name-only revision -- pathspecs`` reports.

    A listed path is omitted only when its bytes at revision have the listed
    historical digest and its current bytes have the migrated digest.
    """
    names = subprocess.check_output(['git', 'diff', '--name-only', revision, '--', *map(str, pathspecs)],
                                    cwd=repo, text=True).splitlines()
    remaining = []
    for name in names:
        current = Path(repo) / name
        try:
            historical = historical_blob(repo, revision, name)
        except subprocess.CalledProcessError:
            historical = None
        if not current.is_file():
            remaining.append(name)
        elif historical is None:
            if not _lineage_match(name, None, current.read_bytes()):
                remaining.append(name)
        elif current.read_bytes() == historical or not (name in entries() or name in lineage()) \
                or not matches(name, historical, current.read_bytes()):
            remaining.append(name)
    return remaining


def require_clean(repo, revision, pathspecs, message=None):
    remaining = drift(repo, revision, pathspecs)
    if remaining:
        raise SystemExit((message or f'Inputs differ from {revision}') + ': ' + ', '.join(remaining))


def build_bytes(path, historical, repo):
    """Return the bytes a replay should compile in place of archived historical bytes."""
    relative = normalize(path, repo)
    row = entries().get(relative)
    bridge = lineage().get(relative, {})
    if row is not None and digest(historical) == row[0]:
        expected = row[1]
    elif digest(historical) in bridge:
        expected = expected_current(relative, bridge[digest(historical)])
    else:
        return historical
    current = (Path(repo) / relative).read_bytes()
    if digest(current) != expected:
        raise SystemExit(f'Reviewed migrated bytes differ from the registry: {relative}')
    return current


def overlay(tree, repo, prefix=''):
    """Replace archived files under tree whose bytes are a registered historical snapshot.

    ``prefix`` is the repository path that ``tree`` corresponds to. Returns the
    replaced repository paths.
    """
    tree = Path(tree)
    replaced = []
    for file in sorted(p for p in tree.rglob('*') if p.is_file()):
        relative = (Path(prefix) / file.relative_to(tree)).as_posix()
        if relative not in entries() and relative not in lineage():
            continue
        data = file.read_bytes()
        migrated = build_bytes(relative, data, repo)
        if migrated is not data:
            file.write_bytes(migrated)
            replaced.append(relative)
    return replaced


def main(argv):
    """Shell interface, run from the repository root.

    ``check REVISION PATH...`` authenticates each current file against REVISION.
    ``clean REVISION PATHSPEC...`` replaces ``git diff --exit-code REVISION -- PATHSPEC...``.
    ``pins FILE`` replaces ``sha256sum --check FILE`` with ``pin_matches``.
    ``overlay TREE`` applies ``overlay`` to an archived repository tree.
    ``bytes REVISION PATH`` writes the bytes a replay should compile for the
    archived file at REVISION.
    """
    import sys
    repo = Path.cwd()
    if len(argv) >= 3 and argv[0] == 'check':
        for path in argv[2:]:
            check_file(repo, argv[1], path)
        return 0
    if len(argv) >= 3 and argv[0] == 'clean':
        require_clean(repo, argv[1], argv[2:])
        return 0
    if len(argv) == 2 and argv[0] == 'pins':
        check_pin_file(repo, argv[1])
        return 0
    if len(argv) == 2 and argv[0] == 'overlay':
        for path in overlay(argv[1], repo):
            print(f'Reviewed migrated bytes: {path}')
        return 0
    if len(argv) == 3 and argv[0] == 'bytes':
        sys.stdout.buffer.write(build_bytes(argv[2], historical_blob(repo, argv[1], argv[2]), repo))
        return 0
    raise SystemExit('usage: pr3_reviewed.py check REVISION PATH... | clean REVISION PATHSPEC... | pins FILE | overlay TREE | bytes REVISION PATH')


if __name__ == '__main__':
    import sys
    raise SystemExit(main(sys.argv[1:]))
