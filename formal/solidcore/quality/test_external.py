"""Regression cases for mapping upstream lint positions to a safe edit."""

from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from external import suggested_text


def finding(name, line):
    return {'kind': 'linter.' + name, 'pos': {'line': line, 'column': 2}}


class ExternalFixTests(unittest.TestCase):
    def test_adjacent_intro_binders(self):
        src = 'example := by\r\n  intro x y\r\n  intro z\r\n'
        self.assertEqual(suggested_text(src, [finding('sequentialIntros', 3)]),
                         'example := by\r\n  intro x y z\r\n')

    def test_edits_use_original_positions(self):
        src = '  have bound := foo.bar a b\n  rw [bound]\n  intro a\n  intro b'
        self.assertEqual(suggested_text(src, [finding('haveRw', 1), finding('sequentialIntros', 4)]),
                         '  rw [foo.bar a b]\n  intro a b')

    def test_leave_comments_indentation_and_complex_forms_for_review(self):
        for src in ('  have h := val -- why\n  rw [h]\n', '  have h := by exact v\n    rw [h]\n',
                    '  have h := f (g x)\n  rw [h]\n', '  have h := val\n  rw [h] at branch\n',
                    '  intro x -- why\n  intro y\n'):
            self.assertEqual(suggested_text(src, [finding('haveRw', 1), finding('sequentialIntros', 2)]), src)


if __name__ == '__main__':
    unittest.main()
