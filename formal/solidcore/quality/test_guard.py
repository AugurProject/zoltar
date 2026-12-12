"""Regression cases for guarded automatic proof edits (requires the Lean release in lake_tools/lean-toolchain)."""

from pathlib import Path
import tempfile
import unittest

from guard import checked_change


class GuardTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.source = Path(work.name) / 'GuardExample.lean'
        self.original = 'private def cutoff := 2\ndef bound := cutoff\ntheorem exact_bound : bound = 2 := rfl\n'
        self.source.write_text(self.original)

    def test_equivalent_proof_is_previewed_then_applied(self):
        edit = self.original.replace(':= rfl', ':= by rfl')
        checked_change(self.source, edit)
        self.assertEqual(self.source.read_text(), self.original)
        checked_change(self.source, edit, apply=True)
        self.assertEqual(self.source.read_text(), edit)

    def test_concurrent_edit_survives(self):
        changed = self.original + '-- added while the formatter was running\n'
        self.source.write_text(changed)
        with self.assertRaisesRegex(ValueError, 'changed since'):
            checked_change(self.source, self.original.replace(':= rfl', ':= by rfl'),
                           apply=True, expected=self.original.encode())
        self.assertEqual(self.source.read_text(), changed)

    def test_checked_but_different_programs_are_rejected(self):
        for edit in [
            self.original.replace('2', '3'),
            self.original.replace('bound = 2', 'True').replace('rfl', 'True.intro'),
            self.original.replace('rfl', 'by sorry'),
            self.original + 'axiom extra : False\n',
            'set_option maxHeartbeats 999999\n' + self.original,
        ]:
            with self.subTest(edit=edit), self.assertRaises(ValueError):
                checked_change(self.source, edit, apply=True)
            self.assertEqual(self.source.read_text(), self.original)


if __name__ == '__main__':
    unittest.main()
