import hashlib
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('replay_burn', Path(__file__).with_name('replay_burn.py'))
replay = importlib.util.module_from_spec(spec)
spec.loader.exec_module(replay)

class ReplayTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.proofs = self.root / 'proofs'
        self.current = self.proofs / 'inv39' / 'Current'
        self.current.mkdir(parents=True)
        self.models = self.root / 'models'
        self.models.mkdir()
        self.work = self.root / 'work'
        self.generated = self.models / 'rep.lean'
        self.generated.write_text('import SolidCore.Solidity\n')
        digest = hashlib.sha256(self.generated.read_bytes()).hexdigest()
        self.pin = patch.object(replay, 'MODEL_INPUTS', {'Inv39Generated': ('rep.lean', digest)})
        self.pin.start()
        self.addCleanup(self.pin.stop)
        self.write('Inv39Base', 'import Inv39Generated\n')
        self.write('Rep039BurnProved', 'import Inv39Base\n', current=True)

    def write(self, name, text, current=False):
        target = self.current if current else self.proofs / 'inv39'
        (target / (name + '.lean')).write_text(text)

    def stage(self):
        return replay.stage(self.models, self.work, self.proofs, self.current)

    def test_only_required_closure_in_dependency_order(self):
        self.write('Inv39Historical', 'import Inv39Missing\n')
        order = self.stage()
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039BurnProved'])
        self.assertEqual({p.stem for p in self.work.glob('*.lean')}, set(order))
        self.assertEqual((self.work / 'Inv39Generated.lean').read_bytes(), self.generated.read_bytes())

    def test_duplicate_unreachable_modules_do_not_change_closure(self):
        self.write('Examples', 'import Inv39Missing\n')
        (self.proofs / 'inv40').mkdir()
        (self.proofs / 'inv40' / 'Examples.lean').write_text('')
        self.assertEqual(self.stage(), ['Inv39Generated', 'Inv39Base', 'Rep039BurnProved'])

    def test_every_pinned_model_is_authenticated_even_if_unreachable(self):
        unused = self.models / 'unused.lean'
        unused.write_bytes(b'original')
        pins = {**replay.MODEL_INPUTS, 'Inv32Generated': ('unused.lean', hashlib.sha256(b'original').hexdigest())}
        unused.write_bytes(b'mutated')
        with patch.object(replay, 'MODEL_INPUTS', pins), self.assertRaisesRegex(ValueError, 'Inv32Generated: current generated input hash mismatch'):
            self.stage()
        self.assertFalse(self.work.exists())

    def test_generated_module_cannot_be_shadowed(self):
        self.write('Inv39Generated', '')
        with self.assertRaisesRegex(ValueError, 'Generated input shadows a proof module'):
            self.stage()

    def test_optional_mint_root_selects_its_own_required_closure(self):
        self.write('Rep039MintProved', 'import Inv39Base\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039MintProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039MintProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_replay_forwards_requested_root(self):
        with patch.object(replay, 'stage', return_value=[]) as stage, patch.object(replay.subprocess, 'run') as run:
            replay.replay(self.models, None, dry_run=True, entry='Rep039MintProved')
        self.assertEqual(stage.call_args.kwargs['entry'], 'Rep039MintProved')
        run.assert_not_called()

    def test_optional_history_root_selects_combined_closure(self):
        self.write('Rep039MintProved', 'import Inv39Base\n', current=True)
        self.write('Rep039HistoryProved', 'import Rep039MintProved\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039HistoryProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039MintProved', 'Rep039HistoryProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_cli_selects_default_mint_and_history_roots(self):
        for flags, expected in [([], 'Rep039BurnProved'), (['--with-mint'], 'Rep039MintProved'),
                                (['--with-history'], 'Rep039HistoryProved'),
                                (['--with-mint', '--with-history'], 'Rep039HistoryProved'),
                                (['--with-transfer'], 'Rep039TransferProved'),
                                (['--with-mint', '--with-history', '--with-transfer'], 'Rep039TransferProved'),
                                (['--with-delegate'], 'Rep039DelegateProved'),
                                (['--with-transfer', '--with-delegate'], 'Rep039DelegateProved'),
                                (['--with-approval'], 'Rep039ApprovalProved'),
                                (['--with-delegate', '--with-approval'], 'Rep039ApprovalProved'),
                                (['--with-allowance-history'], 'Rep039AllowanceHistoryProved'),
                                (['--with-approval', '--with-allowance-history'], 'Rep039AllowanceHistoryProved')]:
            with self.subTest(flags=flags), patch.object(replay, 'replay') as run:
                replay.main(['models', 'core', *flags])
                self.assertEqual(run.call_args.kwargs['entry'], expected)

    def test_optional_transfer_root_selects_combined_closure(self):
        self.write('Rep039HistoryProved', 'import Inv39Base\n', current=True)
        self.write('Rep039TransferProved', 'import Rep039HistoryProved\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039TransferProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039HistoryProved', 'Rep039TransferProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_optional_delegate_root_selects_combined_closure(self):
        self.write('Rep039TransferProved', 'import Inv39Base\n', current=True)
        self.write('Rep039DelegateProved', 'import Rep039TransferProved\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039DelegateProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039TransferProved', 'Rep039DelegateProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_optional_approval_root_selects_combined_closure(self):
        self.write('Rep039DelegateProved', 'import Inv39Base\n', current=True)
        self.write('Rep039ApprovalProved', 'import Rep039DelegateProved\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039ApprovalProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039DelegateProved', 'Rep039ApprovalProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_optional_allowance_history_root_selects_combined_closure(self):
        self.write('Rep039ApprovalProved', 'import Inv39Base\n', current=True)
        self.write('Rep039AllowanceHistoryProved', 'import Rep039ApprovalProved\n', current=True)
        order = replay.stage(self.models, self.work, self.proofs, self.current, entry='Rep039AllowanceHistoryProved')
        self.assertEqual(order, ['Inv39Generated', 'Inv39Base', 'Rep039ApprovalProved', 'Rep039AllowanceHistoryProved'])
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_mutated_model_rejected_before_staging(self):
        self.generated.write_bytes(self.generated.read_bytes() + b' ')
        with self.assertRaisesRegex(ValueError, 'hash mismatch'):
            self.stage()
        self.assertFalse(self.work.exists())

    def test_missing_model_rejected(self):
        self.generated.unlink()
        with self.assertRaises(FileNotFoundError):
            self.stage()
        self.assertFalse(self.work.exists())

    def test_missing_project_dependency_rejected(self):
        self.write('Inv39Base', 'import Inv39Missing\n')
        with self.assertRaisesRegex(ValueError, 'missing proof dependency Inv39Missing'):
            self.stage()
        self.assertFalse(self.work.exists())

    def test_cycle_rejected(self):
        self.write('Inv39Base', 'import Rep039BurnProved\n')
        with self.assertRaisesRegex(ValueError, 'Cycle'):
            self.stage()
        self.assertFalse(self.work.exists())

    def test_duplicate_module_rejected(self):
        (self.proofs / 'inv40').mkdir()
        (self.proofs / 'inv40' / 'Inv39Base.lean').write_text('')
        with self.assertRaisesRegex(ValueError, 'Duplicate proof module'):
            self.stage()

    def test_precompiled_module_rejected(self):
        self.work.mkdir()
        (self.work / 'Stale.olean.private').write_bytes(b'stale')
        with self.assertRaisesRegex(ValueError, 'already contains compiled'):
            self.stage()
        self.assertFalse((self.work / 'Rep039BurnProved.lean').exists())

    def test_dry_run_never_executes_lean(self):
        with patch.object(replay, 'stage', return_value=['Rep039BurnProved']), patch.object(replay.subprocess, 'run') as run, patch.object(replay.subprocess, 'check_output') as output:
            replay.replay(self.models, None, dry_run=True)
        run.assert_not_called()
        output.assert_not_called()

    def test_wrong_core_revision_never_executes_lean(self):
        with patch.object(replay, 'stage', return_value=['Rep039BurnProved']), patch.object(replay.subprocess, 'check_output', return_value='wrong'), patch.object(replay.subprocess, 'run') as run:
            with self.assertRaisesRegex(ValueError, 'SolidCore revision mismatch'):
                replay.replay(self.models, self.root)
        run.assert_not_called()

    def test_compilation_stops_at_first_failure(self):
        failure = replay.subprocess.CalledProcessError(1, 'lean')
        with patch.object(replay, 'stage', return_value=['Inv39Generated', 'Rep039BurnProved']), patch.object(replay.subprocess, 'check_output', side_effect=[replay.SOLIDCORE_REVISION, '/core']), patch.object(replay.subprocess, 'run', side_effect=failure) as run:
            with self.assertRaises(replay.subprocess.CalledProcessError):
                replay.replay(self.models, self.root)
        self.assertEqual(run.call_count, 1)
        self.assertTrue(run.call_args.kwargs['check'])
        self.assertIn('-DwarningAsError=true', run.call_args.args[0])

if __name__ == '__main__':
    unittest.main()
