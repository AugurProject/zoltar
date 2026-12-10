"""Focused closure, environment, compilation selection and axiom enforcement tests."""

import json
import shutil
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import replay_inv48

class ClosureTests(unittest.TestCase):
    def setUp(self):
        self.directory = TemporaryDirectory(prefix='inv48-integration-test-')
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name)
        self.registry = self.root / 'inv39-sources.json'
        self.registry.write_text(json.dumps({'modules': [dict(
            module='Existing', path='Existing.lean', model_relative_path=None,
            sha256=replay_inv48.digest(b'-- registered source\n'),
        )]}))
        (self.root / 'Existing.lean').write_bytes(b'-- registered source\n')
        (self.root / 'Model.lean').write_bytes(b'import Existing\n')
        (self.root / 'Entry.lean').write_bytes(b'/- nested /- import Poison -/ -/\nimport Model\n')
        self.manifest = dict(
            entries=['Entry'], inv39_registry_sha256=replay_inv48.digest(self.registry.read_bytes()),
            modules={'Existing': {'inv39': 'Existing'}},
            topological_order=['Existing', 'Model', 'Entry'],
        )
        for name in ('Model', 'Entry'):
            data = (self.root / (name + '.lean')).read_bytes()
            self.manifest['modules'][name] = dict(
                root='models' if name == 'Model' else 'repo', relative_path=name + '.lean',
                sha256=replay_inv48.digest(data), imports=replay_inv48.imports(data),
            )
        checksums = ''.join(f'{replay_inv48.digest((self.root / (name + ".lean")).read_bytes())}  {name}.lean\n'
                            for name in sorted(self.manifest['modules']))
        self.manifest['closure_sha256'] = replay_inv48.digest(checksums.encode())
        self.path = self.root / 'manifest.json'
        # The production reader uses pinned Git objects; these fixtures provide the
        # same byte-reader boundary without requiring the repository's history.
        def evidence_bytes(relative):
            if relative == 'formal/solidcore/inv39-sources.json':
                return self.registry.read_bytes()
            return (self.root / relative).read_bytes()

        for name, value in [('HERE', self.root), ('REPO', self.root), ('MANIFEST', self.path),
                            ('evidence_bytes', evidence_bytes)]:
            patcher = patch.object(replay_inv48, name, value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def stage(self, suffix='stage'):
        self.path.write_text(json.dumps(self.manifest))
        return replay_inv48.stage(self.root, self.root, self.root, self.root / suffix)

    def test_worktree_edits_do_not_replace_frozen_proof_evidence(self):
        frozen = {
            'formal/solidcore/inv39-sources.json': self.registry.read_bytes(),
            'Existing.lean': (self.root / 'Existing.lean').read_bytes(),
            'Entry.lean': (self.root / 'Entry.lean').read_bytes(),
        }
        (self.root / 'Existing.lean').write_text('-- later main refactor\n')
        (self.root / 'Entry.lean').unlink()
        self.registry.write_text('{}')
        with patch.object(replay_inv48, 'evidence_bytes', side_effect=frozen.__getitem__):
            self.assertEqual(self.stage()[1], ['Existing', 'Model', 'Entry'])
        self.assertEqual((self.root / 'stage/Entry.lean').read_bytes(), frozen['Entry.lean'])

    def test_staging_is_dependency_first_and_reproducible(self):
        self.assertEqual(self.stage()[1], ['Existing', 'Model', 'Entry'])
        self.stage('repeat')
        self.assertEqual((self.root / 'stage/SHA256SUMS').read_bytes(),
                         (self.root / 'repeat/SHA256SUMS').read_bytes())
        self.assertEqual(list((self.root / 'stage').rglob('*.olean')), [])

    def test_changed_model_and_registered_proof_are_rejected_before_staging(self):
        for name in ('Model', 'Existing'):
            with self.subTest(name=name):
                path = self.root / (name + '.lean')
                original = path.read_bytes()
                path.write_bytes(b'-- poisoned\n')
                with self.assertRaisesRegex(ValueError, 'source hash mismatch'):
                    self.stage()
                self.assertFalse((self.root / 'stage').exists())
                path.write_bytes(original)

    def test_missing_import_and_cycle_are_rejected(self):
        del self.manifest['modules']['Existing']
        with self.assertRaisesRegex(ValueError, 'Missing registered source'):
            self.stage()
        self.manifest['modules']['Existing'] = dict(
            root='repo', relative_path='Entry.lean',
            sha256=replay_inv48.digest((self.root / 'Entry.lean').read_bytes()),
        )
        with self.assertRaisesRegex(ValueError, 'Import cycle'):
            self.stage()

    def test_paths_order_and_unused_rows_are_rejected(self):
        self.manifest['modules']['Entry']['relative_path'] = '../Entry.lean'
        with self.assertRaisesRegex(ValueError, 'Nonportable'):
            self.stage()
        self.manifest['modules']['Entry']['relative_path'] = 'Entry.lean'
        self.manifest['topological_order'].reverse()
        with self.assertRaisesRegex(ValueError, 'dependency-first closure'):
            self.stage()

    def test_closure_digest_and_unreachable_rows_are_rejected(self):
        original = self.manifest['closure_sha256']
        self.manifest['closure_sha256'] = '0' * 64
        with self.assertRaisesRegex(ValueError, 'Closure hash mismatch'):
            self.stage()
        self.manifest['closure_sha256'] = original
        self.manifest['modules']['Unused'] = dict(self.manifest['modules']['Model'])
        with self.assertRaisesRegex(ValueError, 'dependency-first closure'):
            self.stage()

    def test_registry_identity_is_mandatory(self):
        self.registry.write_text('{}')
        with self.assertRaisesRegex(ValueError, 'registry hash mismatch'):
            self.stage()

    def test_relocated_bundle_verifies_without_original_sources(self):
        self.stage()
        relocated = self.root / 'relocated'
        shutil.copytree(self.root / 'stage', relocated)
        for name in ('Entry', 'Model', 'Existing'):
            (self.root / (name + '.lean')).unlink()
        self.path.unlink()
        self.registry.unlink()
        replay_inv48.verify(relocated)
        (relocated / 'Model.lean').write_text('-- poisoned\n')
        with self.assertRaisesRegex(ValueError, 'staged source mismatch'):
            replay_inv48.verify(relocated)

    def test_dry_run_never_launches_lean(self):
        self.path.write_text(json.dumps(self.manifest))
        with patch.object(replay_inv48.subprocess, 'run') as run:
            replay_inv48.replay(self.root, self.root, self.root, self.root / 'stage', True)
        run.assert_not_called()

    def test_recursive_axiom_output_is_enforced(self):
        roots = ['Endpoint.first', 'Endpoint.second']
        valid = ("'Endpoint.first' depends on axioms: [propext, Classical.choice,\n Quot.sound]\n"
                 "'Endpoint.second' does not depend on any axioms\n")
        self.assertEqual(replay_inv48.check_axioms(valid, roots)['Endpoint.second'], [])
        for output in (valid.replace('propext', 'sorryAx'),
                       valid.replace('propext', 'Custom.unsound'),
                       valid.splitlines()[0], ''):
            with self.subTest(output=output), self.assertRaises(ValueError):
                replay_inv48.check_axioms(output, roots)

    def test_native_certificates_are_named_not_allowlisted(self):
        roots = ['Endpoint.first']
        certificate = "'Endpoint.first' depends on axioms: [propext, Owner.check._native.native_decide.ax_1_1✝]\n"
        self.assertEqual(replay_inv48.check_axioms(certificate, roots)['Endpoint.first'],
                         ['Owner.check._native.native_decide.ax_1_1✝', 'propext'])
        for axiom in ('Lean.ofReduceBool', 'Custom.check._native.custom.ax_1', 'Owner._native', 'sorryAx'):
            with self.subTest(axiom=axiom), self.assertRaises(ValueError):
                replay_inv48.check_axioms(f"'Endpoint.first' depends on axioms: [propext, {axiom}]\n", roots)

    def endpoint_audit(self, row=None, axioms=None):
        row = dict(dict(axiom='Owner.check._native.native_decide.ax_1', owner='Owner.check', module='OwnerModule',
                        kind='native_decide', closed='true', ownerUses='true', type='42'), **(row or {}))
        axioms = axioms or ['propext', 'Classical.choice', 'Quot.sound', row['axiom']]
        return (f"ENDPOINT Endpoint.first axioms=[{', '.join(axioms)}]\n"
                f"NATIVE theorem=Endpoint.first axiom={row['axiom']} owner={row['owner']} module={row['module']} "
                f"kind={row['kind']} closed={row['closed']} ownerUses={row['ownerUses']} type={row['type']}\n")

    def test_endpoint_certificates_match_the_reviewed_report_exactly(self):
        evidence = {'Endpoint.first': ['Classical.choice', 'Lean.ofReduceBool', 'Lean.trustCompiler', 'Quot.sound', 'propext']}
        reviewed = {'Endpoint.first': dict(standard=['Classical.choice', 'Quot.sound', 'propext'], native=[dict(
            axiom='Owner.check._native.native_decide.ax_1', owner='Owner.check', module='OwnerModule',
            kind='native_decide', closed=True, ownerUses=True, type='42')])}
        rebuilt = {'OwnerModule'}
        self.assertEqual(replay_inv48.check_endpoints(self.endpoint_audit(), rebuilt, reviewed, evidence), reviewed)
        cases = {
            'unexpected axiom': self.endpoint_audit(axioms=['propext', 'Classical.choice', 'Quot.sound',
                                                            'Owner.check._native.native_decide.ax_1', 'Other.ax']),
            'sorryAx': self.endpoint_audit(axioms=['propext', 'Classical.choice', 'Quot.sound', 'sorryAx',
                                                   'Owner.check._native.native_decide.ax_1']),
            'unexpected owner': self.endpoint_audit(dict(owner='Other.check')),
            'library module': self.endpoint_audit(dict(module='SolidCore.Library')),
            'open goal': self.endpoint_audit(dict(closed='false')),
            'unused by owner': self.endpoint_audit(dict(ownerUses='false')),
            'other goal': self.endpoint_audit(dict(type='43')),
            'standard delta': self.endpoint_audit(axioms=['propext', 'Quot.sound', 'Owner.check._native.native_decide.ax_1']),
        }
        for label, output in cases.items():
            with self.subTest(label=label), self.assertRaises(ValueError):
                replay_inv48.check_endpoints(output, rebuilt, reviewed, evidence)
        # Each certificate requirement rejects on its own, even if a reviewed report recorded the bad row.
        custom = 'Owner.check._native.custom_decide.ax_1'
        for change in (dict(owner='Other.check'), dict(module='SolidCore.Library'), dict(closed='false'),
                       dict(ownerUses='false'), dict(kind='custom_decide', axiom=custom)):
            bad = dict(reviewed['Endpoint.first']['native'][0])
            bad.update({k: {'true': True, 'false': False}.get(v, v) for k, v in change.items()})
            recorded = {'Endpoint.first': dict(standard=reviewed['Endpoint.first']['standard'], native=[bad])}
            axioms = ['propext', 'Classical.choice', 'Quot.sound', bad['axiom']]
            with self.subTest(change=change), self.assertRaises(ValueError):
                replay_inv48.check_endpoints(self.endpoint_audit(change, axioms), rebuilt, recorded, evidence)
        without_native = {'Endpoint.first': ['Classical.choice', 'Quot.sound', 'propext']}
        with self.assertRaises(ValueError):
            replay_inv48.check_endpoints(self.endpoint_audit(), rebuilt, reviewed, without_native)

    def test_replay_uses_lake_dependencies_and_fresh_project_objects(self):
        self.path.write_text(json.dumps(self.manifest))
        self.manifest['entries'] = ['Entry']
        self.path.write_text(json.dumps(self.manifest))
        dependency = dict(root='solidcore', relative_path='Existing.lean',
                          sha256=replay_inv48.digest((self.root / 'Existing.lean').read_bytes()))
        self.manifest['modules']['Existing'] = dependency
        self.path.write_text(json.dumps(self.manifest))
        roots = {'Entry': ['Endpoint.final']}
        calls = []
        def run(args, cwd, env):
            calls.append((args, cwd, env.copy()))
            if Path(args[-1]).stem == 'EndpointNativeAudit':
                return 'ENDPOINT Endpoint.final axioms=[propext]'
            return "'Endpoint.final' depends on axioms: [propext]"
        reviewed = self.root / 'reviewed.json'
        reviewed.write_text(json.dumps({'Endpoint.final': dict(standard=['propext'], native=[])}))
        evidence = self.root / 'evidence.json'
        evidence.write_text(json.dumps({'endpoints': {'Entry': {'Endpoint.final': ['propext']}}}))
        with patch.object(replay_inv48, 'ENDPOINT_ROOTS', roots), \
                patch.object(replay_inv48, 'REVIEWED_436', reviewed), \
                patch.object(replay_inv48, 'EVIDENCE_428', evidence), \
                patch.object(replay_inv48, 'environment', return_value=(
                    {'LEAN_PATH': '/complete/lake/build'}, {}, 'pinned')), \
                patch.object(replay_inv48, 'command', side_effect=run):
            replay_inv48.replay(self.root, self.root, self.root, self.root / 'stage', False)
        compiled = [Path(args[-1]).stem for args, _, _ in calls]
        self.assertEqual(compiled, ['ReplaySmoke', 'Model', 'Entry', 'EndpointAxioms', 'EndpointNativeAudit'])
        for args, cwd, env in calls:
            self.assertEqual(cwd, self.root / 'stage')
            self.assertEqual(env['LEAN_PATH'], str(cwd / 'objects') + ':/complete/lake/build')
        self.assertTrue((self.root / 'stage/endpoint-axioms.json').exists())

    def test_reaudit_requires_the_authenticated_retained_replay(self):
        self.manifest['entries'] = ['Entry']
        # A prebuilt library module has no replay object and must not be required.
        self.manifest['modules']['Existing'] = dict(root='solidcore', relative_path='Existing.lean',
                                                    sha256=replay_inv48.digest((self.root / 'Existing.lean').read_bytes()))
        self.path.write_text(json.dumps(self.manifest))
        work = self.root / 'retained'
        replay_inv48.stage(self.root, self.root, self.root, work)
        registry = json.loads(self.path.read_text())
        self.assertTrue(any(row.get('root') in ('toolchain', 'solidcore') for row in registry['modules'].values()))
        objects = work / 'objects'
        for name, row in registry['modules'].items():
            if row.get('root') not in ('toolchain', 'solidcore'):
                target = objects / (name.replace('.', '/') + '.olean')
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(name.encode())
        listing = self.root / 'objects.sha256'
        listing.write_text(''.join(f'{replay_inv48.digest(p.read_bytes())}  {p.relative_to(objects)}\n'
                                   for p in sorted(objects.rglob('*.olean'))))
        (work / 'dependencies.json').write_text(json.dumps(dict(version='pinned', hashes={}, lean_path='/lake')))
        reviewed = self.root / 'reviewed.json'
        reviewed.write_text(json.dumps({'Endpoint.final': dict(standard=['propext'], native=[])}))
        evidence = self.root / 'evidence.json'
        evidence.write_text(json.dumps({'endpoints': {'Entry': {'Endpoint.final': ['propext']}}}))
        calls = []
        def run(args, cwd, env):
            calls.append(args)
            if Path(args[-1]).stem == 'EndpointNativeAudit':
                return 'ENDPOINT Endpoint.final axioms=[propext]'
            return "'Endpoint.final' depends on axioms: [propext]"
        def reaudit(snapshot=None):
            with patch.object(replay_inv48, 'ENDPOINT_ROOTS', {'Entry': ['Endpoint.final']}), \
                    patch.object(replay_inv48, 'REVIEWED_436', reviewed), \
                    patch.object(replay_inv48, 'EVIDENCE_428', evidence), \
                    patch.object(replay_inv48, 'environment', return_value=(
                        {}, snapshot if snapshot is not None else {}, 'pinned')), \
                    patch.object(replay_inv48, 'command', side_effect=run):
                replay_inv48.reaudit(work, self.root, self.root, listing)
        reaudit()
        self.assertEqual([Path(a[-1]).stem for a in calls], ['EndpointAxioms', 'EndpointNativeAudit'])
        self.assertIn('-DElab.async=false', calls[0])
        with self.assertRaises(ValueError):
            reaudit({'/changed': 'digest'})
        target = next(objects.rglob('*.olean'))
        target.write_bytes(b'tampered')
        with self.assertRaises(ValueError):
            reaudit()
        target.unlink()
        with self.assertRaises(ValueError):
            reaudit()
        target.write_bytes(b'restored')
        listing.write_text(''.join(f'{replay_inv48.digest(p.read_bytes())}  {p.relative_to(objects)}\n'
                                   for p in sorted(objects.rglob('*.olean'))))
        reaudit()
        registry = json.loads(self.path.read_text())
        self.manifest['modules']['Model']['sha256'] = '0' * 64
        self.path.write_text(json.dumps(dict(registry, closure_sha256='0' * 64)))
        with self.assertRaises(ValueError):
            reaudit()

    def test_smoke_cannot_succeed_without_registered_generated_probe(self):
        self.path.write_text(json.dumps(self.manifest))
        with patch.object(replay_inv48, 'ENDPOINT_ROOTS', {'Entry': []}), \
                patch.object(replay_inv48, 'environment') as environment:
            with self.assertRaisesRegex(ValueError, 'Smoke requires registered Inv08Generated'):
                replay_inv48.replay(self.root, self.root, self.root, self.root / 'stage', False, True)
        environment.assert_not_called()

    def test_binary_mismatch_rejected_before_lake_commands(self):
        (self.root / 'bin').mkdir()
        (self.root / 'bin/lean').write_bytes(b'wrong compiler')
        with patch.object(replay_inv48, 'command') as run:
            with self.assertRaisesRegex(ValueError, 'binary hash mismatch'):
                replay_inv48.environment(self.root, self.root, {'lean_binary_sha256': 'bad'})
        run.assert_not_called()

if __name__ == '__main__':
    unittest.main()
