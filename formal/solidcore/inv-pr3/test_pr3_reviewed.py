"""Mutation tests for the reviewed PR3 migration authentication."""

from hashlib import sha256
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.dont_write_bytecode = True
import pr3_reviewed as PR3  # noqa: E402

PROOF = 'formal/solidcore/invX/Proof.lean'
DRIVER = 'formal/solidcore/invX/replay.py'
OLDER = 'formal/solidcore/invX/Older.lean'
SOLIDITY = 'solidity/contracts/A.sol'
CHAIN = 'formal/solidcore/invX/Chain.lean'
ADDED = 'formal/solidcore/invY/Added.lean'
OLD, NEW = b'theorem old : True := trivial\n', b'theorem new : True := trivial\n'


def digest(data):
    return sha256(data).hexdigest()


class Fixture(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory(prefix='pr3-reviewed-test-')
        self.addCleanup(self.tmp.cleanup)
        self.repo = Path(self.tmp.name)
        env = {**os.environ, 'GIT_AUTHOR_NAME': 't', 'GIT_AUTHOR_EMAIL': 't@example.invalid',
               'GIT_COMMITTER_NAME': 't', 'GIT_COMMITTER_EMAIL': 't@example.invalid'}
        self.git = lambda *a: subprocess.check_output(['git', *a], cwd=self.repo, env=env, text=True).strip()
        self.git('init', '-q')
        self.write(OLDER, b'old historical revision\n')
        self.write(PROOF, OLD)
        self.write(CHAIN, b'chain v1\n')
        self.write(DRIVER, b"require(version == '4.28.0')\n")
        self.write(SOLIDITY, b'contract A {}\n')
        self.git('add', '-A')
        self.git('commit', '-qm', 'historical')
        self.historical = self.git('rev-parse', 'HEAD')
        self.write(OLDER, b'pre-migration revision\n')
        self.write(CHAIN, b'chain v2\n')
        self.write(ADDED, b'added later\n')
        self.git('add', '-A')
        self.git('commit', '-qm', 'base')
        self.base = self.git('rev-parse', 'HEAD')
        # The reviewed migration.
        self.write(PROOF, NEW)
        self.write(DRIVER, b"require(version == '4.36.0')\n")
        self.write(CHAIN, b'chain v3\n')
        self.registry = self.repo / 'registry.json'
        self.set_entries({
            CHAIN: (b'chain v2\n', b'chain v3\n'),
            PROOF: (OLD, NEW),
            DRIVER: (b"require(version == '4.28.0')\n", b"require(version == '4.36.0')\n"),
        })

    def write(self, path, data):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)

    def set_entries(self, rows, base=None, raw=None):
        entries = raw if raw is not None else {
            path: {'historical': digest(old), 'migrated': digest(new)} for path, (old, new) in rows.items()}
        self.registry.write_text(json.dumps({'schema': 1, 'base': base or self.base, 'entries': entries}))
        PR3.REGISTRY = self.registry
        PR3._ENTRIES = None
        PR3.LINEAGE = self.repo / 'lineage.json'
        PR3._LINEAGE = None
        PR3.HISTORICAL = self.repo / 'historical.json'
        PR3._HISTORICAL = None

    def blob(self, path, revision=None):
        return PR3.historical_blob(self.repo, revision or self.historical, path)

    def current(self, path):
        return (self.repo / path).read_bytes()


class MigrationTests(Fixture):
    # Exact equality for unlisted evidence.
    def test_unlisted_requires_exact_bytes(self):
        self.assertTrue(PR3.matches(SOLIDITY, self.blob(SOLIDITY), self.current(SOLIDITY)))
        self.write(SOLIDITY, b'contract A { }\n')
        self.assertFalse(PR3.matches(SOLIDITY, self.blob(SOLIDITY), self.current(SOLIDITY)))

    def test_listed_migrated_bytes_authenticate(self):
        self.assertTrue(PR3.matches(PROOF, self.blob(PROOF), self.current(PROOF)))
        PR3.check_file(self.repo, self.historical, PROOF)

    def test_listed_rejects_unmigrated_bytes(self):
        self.write(PROOF, OLD)
        self.assertFalse(PR3.matches(PROOF, self.blob(PROOF), self.current(PROOF)))
        with self.assertRaises(SystemExit):
            PR3.check_file(self.repo, self.historical, PROOF)

    def test_listed_rejects_tampered_bytes(self):
        self.write(PROOF, NEW + b'-- edit\n')
        self.assertFalse(PR3.matches(PROOF, self.blob(PROOF), self.current(PROOF)))

    def test_listed_rejects_other_historical_bytes(self):
        self.assertFalse(PR3.matches(PROOF, b'some other revision\n', self.current(PROOF)))

    def test_absolute_paths_need_repository(self):
        with self.assertRaises(SystemExit):
            PR3.matches(self.repo / PROOF, OLD, NEW)
        self.assertTrue(PR3.matches(self.repo / PROOF, OLD, NEW, self.repo))

    def test_registry_rejects_evidence_and_malformed_rows(self):
        good = {'historical': digest(OLD), 'migrated': digest(NEW)}
        for raw in ({SOLIDITY: good}, {'docs/reference/invariants.html': good},
                    {'formal/solidcore/../solidity/contracts/A.sol': good}, {'/' + PROOF: good},
                    {PROOF: {'historical': digest(OLD), 'migrated': digest(OLD)}},
                    {PROOF: {'historical': 'abc', 'migrated': digest(NEW)}},
                    {PROOF: {**good, 'extra': 1}}):
            with self.subTest(raw=raw):
                self.set_entries(None, raw=raw)
                with self.assertRaises(SystemExit):
                    PR3.entries()
        with self.assertRaises(SystemExit):
            self.set_entries({PROOF: (OLD, NEW)}, base='short')
            PR3.entries()

    def test_inner_comparison_composes_with_pre_migration_bytes(self):
        seen = []

        def inner(historical, candidate):
            seen.append((historical, candidate))
            return candidate == OLD
        self.assertTrue(PR3.matches(PROOF, b'audited documentation predecessor\n', NEW, self.repo, inner))
        self.assertEqual(seen, [(b'audited documentation predecessor\n', OLD)])
        self.assertFalse(PR3.matches(PROOF, b'x', NEW, self.repo, lambda h, c: False))
        self.assertFalse(PR3.matches(PROOF, OLD, OLD, self.repo, lambda h, c: True))
        self.assertTrue(PR3.matches(SOLIDITY, b'a', b'b', self.repo, lambda h, c: True))

    def test_inner_rejects_tampered_registry_history(self):
        self.set_entries({PROOF: (b'not the base bytes\n', NEW)})
        self.assertFalse(PR3.matches(PROOF, OLD, NEW, self.repo, lambda h, c: True))

    def test_drift_omits_only_reviewed_migration(self):
        # Without a lineage bridge, files that changed before the base drift; so does an added file.
        unbridged = [CHAIN, OLDER, ADDED]
        self.assertEqual(PR3.drift(self.repo, self.historical, ['formal/solidcore']), unbridged)
        self.write(DRIVER, b"require(version == '4.28.1')\n")
        self.assertEqual(PR3.drift(self.repo, self.historical, ['formal/solidcore']), [CHAIN, OLDER, DRIVER, ADDED])
        self.assertEqual(PR3.drift(self.repo, self.base, ['formal/solidcore', f':(exclude){DRIVER}']), [])
        (self.repo / PROOF).unlink()
        self.assertIn(PROOF, PR3.drift(self.repo, self.base, ['formal/solidcore']))
        with self.assertRaises(SystemExit):
            PR3.require_clean(self.repo, self.base, ['formal/solidcore'])

    def test_drift_reports_unlisted_solidity(self):
        self.write(SOLIDITY, b'contract B {}\n')
        self.assertEqual(PR3.drift(self.repo, self.base, ['solidity']), [SOLIDITY])

    def test_build_bytes_substitutes_only_the_reviewed_snapshot(self):
        self.assertEqual(PR3.build_bytes(PROOF, OLD, self.repo), NEW)
        older = self.blob(OLDER)
        self.assertIs(PR3.build_bytes(OLDER, older, self.repo), older)
        self.assertEqual(PR3.build_bytes(PROOF, b'older\n', self.repo), b'older\n')
        self.write(PROOF, NEW + b'-- edit\n')
        with self.assertRaises(SystemExit):
            PR3.build_bytes(PROOF, OLD, self.repo)

    def test_overlay_replaces_reviewed_snapshots_only(self):
        tree = self.repo / 'stage'
        tree.mkdir()
        archive = subprocess.check_output(['git', 'archive', self.historical], cwd=self.repo)
        subprocess.run(['tar', '-xf', '-', '-C', tree], input=archive, check=True)
        replaced = PR3.overlay(tree, self.repo)
        self.assertEqual(replaced, [PROOF, DRIVER])
        self.assertEqual((tree / PROOF).read_bytes(), NEW)
        self.assertEqual((tree / OLDER).read_bytes(), b'old historical revision\n')
        self.assertEqual((tree / SOLIDITY).read_bytes(), b'contract A {}\n')

    def test_cli_is_fail_closed(self):
        script = HERE / 'pr3_reviewed.py'

        def cli(*args):
            env = {**os.environ, 'PR3_TEST_REGISTRY': str(self.registry)}
            return subprocess.run([sys.executable, '-B', '-c',
                                   'import sys, os; sys.path.insert(0, sys.argv[1]); import pr3_reviewed as P;'
                                   ' from pathlib import Path; P.REGISTRY = Path(os.environ["PR3_TEST_REGISTRY"]);'
                                   ' raise SystemExit(P.main(sys.argv[2:]))', str(HERE), *args],
                                  cwd=self.repo, env=env, capture_output=True).returncode
        self.assertEqual(cli('check', self.historical, PROOF, SOLIDITY), 0)
        self.assertEqual(cli('clean', self.base, 'formal/solidcore', 'solidity'), 0)
        self.write(SOLIDITY, b'contract C {}\n')
        self.assertNotEqual(cli('check', self.historical, SOLIDITY), 0)
        self.assertNotEqual(cli('clean', self.base, 'solidity'), 0)
        self.write(PROOF, OLD)
        self.assertNotEqual(cli('check', self.historical, PROOF), 0)
        self.assertNotEqual(cli('bogus'), 0)


class RegisterTests(Fixture):
    """Proposal rules: mechanical pin migrations, attested bytes, everything else unlisted."""

    def propose(self, attest=(), digest_map=None):
        import register
        cwd = os.getcwd()
        os.chdir(self.repo)
        try:
            return register.propose(self.base, dict(attest), digest_map or {})
        finally:
            os.chdir(cwd)

    def test_mechanical_and_chained_pins(self):
        pins = 'formal/solidcore/invX/inputs.sha256'
        self.write(pins, f'{digest(OLD)}  {PROOF}\n'.encode())
        self.git('add', pins)
        self.git('commit', '-qm', 'pins', '--', pins)
        self.base = self.git('rev-parse', 'HEAD')
        self.write(pins, f'{digest(NEW)}  {PROOF}\n'.encode())
        entries, refused = self.propose(attest={PROOF: digest(NEW), CHAIN: digest(b'chain v3\n')})
        self.assertEqual(set(entries), {PROOF, DRIVER, CHAIN, pins})
        self.assertEqual(entries[DRIVER]['migrated'], digest(self.current(DRIVER)))
        self.assertEqual(refused, {})

    def test_unattested_structural_edits_stay_unlisted(self):
        entries, refused = self.propose()
        self.assertNotIn(PROOF, entries)
        self.assertIn(PROOF, refused)
        self.assertIn(DRIVER, entries)

    def test_wrong_attested_digest_is_refused(self):
        entries, refused = self.propose(attest={PROOF: digest(b'other')})
        self.assertNotIn(PROOF, entries)

    def test_mechanical_rejects_extra_edits(self):
        self.write(DRIVER, b"require(version == '4.36.0')\nextra()\n")
        entries, refused = self.propose()
        self.assertNotIn(DRIVER, entries)

    def test_evidence_is_never_proposed(self):
        self.write(SOLIDITY, b'contract A { }\n')
        entries, refused = self.propose(attest={SOLIDITY: digest(b'contract A { }\n')})
        self.assertNotIn(SOLIDITY, entries)


class LineageTests(Fixture):
    """Exact reviewed bridges from older pinned blobs to pre-migration bytes."""

    def set_lineage(self, rows):
        entries = [dict(path=path, historical=None if old is None else digest(old), base=digest(new), kind=kind,
                        commits=['abc'], revisions=[self.historical], reason='reviewed') for path, old, new, kind in rows]
        (self.repo / 'lineage.json').write_text(json.dumps({'schema': 1, 'entries': entries}))
        PR3._LINEAGE = None

    def test_documentation_bridge(self):
        self.assertFalse(PR3.matches(OLDER, self.blob(OLDER), self.current(OLDER)))
        self.set_lineage([(OLDER, b'old historical revision\n', b'pre-migration revision\n', 'documentation')])
        self.assertTrue(PR3.matches(OLDER, self.blob(OLDER), self.current(OLDER)))
        PR3.check_file(self.repo, self.historical, OLDER)
        self.write(OLDER, b'pre-migration revision, edited\n')
        self.assertFalse(PR3.matches(OLDER, self.blob(OLDER), self.current(OLDER)))
        self.assertFalse(PR3.matches(OLDER, b'another old revision\n', b'pre-migration revision\n'))

    def test_bridge_composes_with_the_migration(self):
        self.set_lineage([(CHAIN, b'chain v1\n', b'chain v2\n', 'proof-refactor')])
        self.assertTrue(PR3.matches(CHAIN, b'chain v1\n', b'chain v3\n'))
        self.assertFalse(PR3.matches(CHAIN, b'chain v1\n', b'chain v2\n'))
        self.assertEqual(PR3.build_bytes(CHAIN, b'chain v1\n', self.repo), b'chain v3\n')
        self.assertEqual(PR3.build_bytes(CHAIN, b'chain v0\n', self.repo), b'chain v0\n')
        self.write(CHAIN, b'chain v4\n')
        with self.assertRaises(SystemExit):
            PR3.build_bytes(CHAIN, b'chain v1\n', self.repo)

    def test_added_after_baseline(self):
        self.assertIn(ADDED, PR3.drift(self.repo, self.historical, ['formal/solidcore']))
        self.set_lineage([(ADDED, None, b'added later\n', 'added-after-baseline'),
                          (OLDER, b'old historical revision\n', b'pre-migration revision\n', 'documentation'),
                          (CHAIN, b'chain v1\n', b'chain v2\n', 'proof-refactor')])
        self.assertEqual(PR3.drift(self.repo, self.historical, ['formal/solidcore']), [])
        self.write(ADDED, b'added later, edited\n')
        self.assertEqual(PR3.drift(self.repo, self.historical, ['formal/solidcore']), [ADDED])

    def test_overlay_bridges_archived_older_blobs(self):
        self.set_lineage([(CHAIN, b'chain v1\n', b'chain v2\n', 'proof-refactor')])
        tree = self.repo / 'stage'
        tree.mkdir()
        archive = subprocess.check_output(['git', 'archive', self.historical], cwd=self.repo)
        subprocess.run(['tar', '-xf', '-', '-C', tree], input=archive, check=True)
        self.assertIn(CHAIN, PR3.overlay(tree, self.repo))
        self.assertEqual((tree / CHAIN).read_bytes(), b'chain v3\n')
        self.assertEqual((tree / OLDER).read_bytes(), b'old historical revision\n')

    def test_pin_matches_exact_migration_and_bridged_history(self):
        self.set_lineage([(OLDER, b'old historical revision\n', b'pre-migration revision\n', 'documentation'),
                          (CHAIN, b'chain v1\n', b'chain v2\n', 'proof-refactor')])
        self.assertTrue(PR3.pin_matches(PROOF, digest(OLD), NEW))
        self.assertTrue(PR3.pin_matches(PROOF, digest(NEW), NEW))
        self.assertFalse(PR3.pin_matches(PROOF, digest(OLD), OLD + b'x'))
        self.assertTrue(PR3.pin_matches(OLDER, digest(b'old historical revision\n'), b'pre-migration revision\n'))
        self.assertTrue(PR3.pin_matches(CHAIN, digest(b'chain v1\n'), b'chain v3\n'))
        self.assertFalse(PR3.pin_matches(CHAIN, digest(b'chain v1\n'), b'chain v2\n'))
        self.assertFalse(PR3.pin_matches(SOLIDITY, digest(b'contract B {}\n'), self.current(SOLIDITY)))
        pins = self.repo / 'pins.sha256'
        chain_pin, solidity_pin = digest(b'chain v1\n'), digest(b'contract A {}\n')
        pins.write_text(f'{chain_pin}  {CHAIN}\n{solidity_pin}  {SOLIDITY}\n')
        PR3.check_pin_file(self.repo, pins)
        self.write(SOLIDITY, b'contract C {}\n')
        with self.assertRaises(SystemExit):
            PR3.check_pin_file(self.repo, pins)

    def test_lineage_validation(self):
        good = dict(path=OLDER, historical=digest(b'a'), base=digest(b'b'), kind='documentation',
                    commits=['abc'], revisions=['def'], reason='r')
        for bad in (dict(good, path=SOLIDITY), dict(good, path='docs/reference/invariants.html'),
                    dict(good, kind='anything'), dict(good, historical=None),
                    dict(good, kind='added-after-baseline'), dict(good, commits=[]), dict(good, reason=' '),
                    dict(good, base=digest(b'a')), dict(good, extra=1)):
            with self.subTest(bad=bad):
                (self.repo / 'lineage.json').write_text(json.dumps({'schema': 1, 'entries': [bad]}))
                PR3._LINEAGE = None
                with self.assertRaises(SystemExit):
                    PR3.lineage()
        (self.repo / 'lineage.json').write_text(json.dumps({'schema': 1, 'entries': [good, good]}))
        PR3._LINEAGE = None
        with self.assertRaises(SystemExit):
            PR3.lineage()


class HistoricalSourceTests(Fixture):
    """Pinned historical proofs compiled in place of a later pre-migration refactor."""

    def set_historical(self, rows):
        entries = [dict(path=path, historical=digest(old), current=digest(base), introduced='abc', commits=['def'],
                        revisions=[self.historical], ported=None if port is None else digest(port), reason='reviewed')
                   for path, old, base, port in rows]
        (self.repo / 'historical.json').write_text(json.dumps({'schema': 1, 'entries': entries}))
        for _, _, _, port in rows:
            if port is not None:
                (self.repo / 'historical').mkdir(exist_ok=True)
                (self.repo / 'historical' / f'{digest(port)}.lean').write_bytes(port)
        PR3._HISTORICAL = None

    def test_unlisted_paths_and_other_blobs_are_not_substituted(self):
        self.assertIsNone(PR3.historical_source(CHAIN, b'chain v1\n', b'chain v3\n'))
        self.set_historical([(CHAIN, b'chain v1\n', b'chain v2\n', None)])
        self.assertIsNone(PR3.historical_source(CHAIN, b'chain v0\n', b'chain v3\n'))
        self.assertIsNone(PR3.historical_source(PROOF, b'chain v1\n', NEW))

    def test_listed_blob_is_compiled_while_current_stays_exact(self):
        self.set_historical([(CHAIN, b'chain v1\n', b'chain v2\n', None)])
        # The base bytes are migrated in the registry, so only the migrated bytes are accepted.
        self.assertEqual(PR3.historical_source(CHAIN, b'chain v1\n', b'chain v3\n'), b'chain v1\n')
        for current in (b'chain v2\n', b'chain v4\n', b'chain v1\n'):
            with self.subTest(current=current), self.assertRaises(SystemExit):
                PR3.historical_source(CHAIN, b'chain v1\n', current)
        # An unmigrated path must stay exactly at its base bytes.
        self.set_historical([(OLDER, b'old historical revision\n', b'pre-migration revision\n', None)])
        self.assertEqual(PR3.historical_source(OLDER, b'old historical revision\n', self.current(OLDER)),
                         b'old historical revision\n')
        with self.assertRaises(SystemExit):
            PR3.historical_source(OLDER, b'old historical revision\n', b'pre-migration revision, edited\n')

    def test_reviewed_port_is_exact(self):
        port = b'chain v1, ported\n'
        self.set_historical([(CHAIN, b'chain v1\n', b'chain v2\n', port)])
        PR3.HISTORICAL = self.repo / 'historical.json'
        self.assertEqual(PR3.historical_source(CHAIN, b'chain v1\n', b'chain v3\n'), port)
        (self.repo / 'historical' / f'{digest(port)}.lean').write_bytes(port + b'x')
        with self.assertRaises(SystemExit):
            PR3.historical_source(CHAIN, b'chain v1\n', b'chain v3\n')

    def test_historical_validation(self):
        good = dict(path=CHAIN, historical=digest(b'a'), current=digest(b'b'), introduced='abc', commits=['d'],
                    revisions=['e'], ported=None, reason='r')
        for bad in (dict(good, path=SOLIDITY), dict(good, path='docs/reference/invariants.html'),
                    dict(good, current=digest(b'a')), dict(good, ported=digest(b'a')), dict(good, ported='x'),
                    dict(good, commits=[]), dict(good, revisions=[]), dict(good, reason=' '),
                    dict(good, extra=1), {k: v for k, v in good.items() if k != 'ported'}):
            with self.subTest(bad=bad):
                (self.repo / 'historical.json').write_text(json.dumps({'schema': 1, 'entries': [bad]}))
                PR3._HISTORICAL = None
                with self.assertRaises(SystemExit):
                    PR3.historical_entries()
        (self.repo / 'historical.json').write_text(json.dumps({'schema': 1, 'entries': [good, good]}))
        PR3._HISTORICAL = None
        with self.assertRaises(SystemExit):
            PR3.historical_entries()


class RepositoryRegistryTests(unittest.TestCase):
    def test_tracked_historical_sources_match_git_history(self):
        PR3.HISTORICAL = HERE / 'historical.json'
        PR3._HISTORICAL = None
        PR3.LINEAGE = HERE / 'lineage.json'
        PR3._LINEAGE = None
        rows = PR3.historical_entries()
        repo = HERE.parents[2]
        base = json.loads((HERE / 'sources.json').read_text(encoding='utf-8'))['base']

        def blob(revision, path):
            return subprocess.check_output(['git', 'cat-file', 'blob', f'{revision}:{path}'], cwd=repo)
        for (path, old), row in rows.items():
            with self.subTest(path=path):
                self.assertEqual(digest(blob(row['introduced'], path)), old)
                self.assertEqual(digest(blob(base, path)), row['current'])
                touching = set()
                for revision in row['revisions']:
                    self.assertEqual(digest(blob(revision, path)), old)
                    touching.update(subprocess.check_output(
                        ['git', 'log', '--format=%H', f'{revision}..{base}', '--', path], cwd=repo, text=True).split())
                self.assertEqual(sorted(touching), row['commits'])
                # A lineage bridge for the same blob would authenticate the refactored file instead.
                self.assertNotIn(old, PR3.lineage().get(path, {}))
                if row['ported'] is not None:
                    port = (HERE / 'historical' / f'{row["ported"]}.lean').read_bytes()
                    self.assertEqual(digest(port), row['ported'])

    def test_tracked_registry_is_valid(self):
        PR3.REGISTRY = HERE / 'sources.json'
        PR3._ENTRIES = None
        rows = PR3.entries()
        self.assertTrue(all(path.startswith(PR3.PREFIX) for path in rows))

    def test_tracked_lineage_matches_git_history(self):
        PR3.LINEAGE = HERE / 'lineage.json'
        PR3._LINEAGE = None
        PR3.lineage()
        repo = HERE.parents[2]
        data = json.loads(PR3.LINEAGE.read_text(encoding='utf-8'))
        base = json.loads((HERE / 'sources.json').read_text(encoding='utf-8'))['base']
        self.assertEqual(data['base'], base)

        def blob(revision, path):
            result = subprocess.run(['git', 'cat-file', 'blob', f'{revision}:{path}'], cwd=repo, capture_output=True)
            return result.stdout if result.returncode == 0 else None
        for row in data['entries']:
            with self.subTest(path=row['path'], historical=row['historical']):
                self.assertEqual(digest(blob(base, row['path'])), row['base'])
                touching = set()
                for revision in row['revisions']:
                    old = blob(revision, row['path'])
                    self.assertEqual(None if old is None else digest(old), row['historical'])
                    touching.update(subprocess.check_output(
                        ['git', 'log', '--format=%H', f'{revision}..{base}', '--', row['path']],
                        cwd=repo, text=True).split())
                self.assertEqual(sorted(touching), row['commits'])


if __name__ == '__main__':
    unittest.main()
