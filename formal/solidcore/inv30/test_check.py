"""Regression tests for the claim, source, and axiom checks."""

from pathlib import Path
import re
from tempfile import TemporaryDirectory
import unittest

from check import CATALOGUE, CLAIM, HERE, REPO, THEOREMS, verify_axioms, verify_claim, verify_sources


class BindingTest(unittest.TestCase):
    def setUp(self):
        self.catalogue = (REPO / CATALOGUE).read_text(encoding='utf-8')

    def test_unrelated_catalogue_edits_are_allowed(self):
        unrelated = '<!-- Unrelated catalogue update -->\n' + self.catalogue
        verify_claim(unrelated)

    def test_property_change_is_rejected(self):
        edited = self.catalogue.replace(CLAIM, CLAIM.replace('higher', 'lower'))
        self.assertNotEqual(edited, self.catalogue)
        with self.assertRaisesRegex(ValueError, 'required property'):
            verify_claim(edited)

    def test_duplicate_entry_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            verify_claim(self.catalogue + '<details id="inv-30"></details>')

    def inv30_entry(self):
        match = re.search(r'<details class="invariant-entry" id="inv-30">.*?</details>',
                          self.catalogue, re.DOTALL)
        self.assertIsNotNone(match)
        return match.group()

    def test_commented_out_sole_entry_is_rejected(self):
        entry = self.inv30_entry()
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            verify_claim(self.catalogue.replace(entry, f'<!--{entry}-->'))

    def test_inert_copies_do_not_duplicate_live_entry(self):
        entry = self.inv30_entry()
        copies = {'comment': f'<!--{entry}-->', 'template': f'<template>{entry}</template>'}
        for kind, copy in copies.items():
            with self.subTest(kind=kind):
                verify_claim(self.catalogue.replace(entry, copy + entry))

    def test_current_source_and_source_mutation(self):
        verify_sources(REPO)
        with TemporaryDirectory() as work:
            root = Path(work)
            first = (HERE / 'sources.sha256').read_text().splitlines()[0].split('  ', 1)[1]
            path = root / first
            path.parent.mkdir(parents=True)
            path.write_bytes((REPO / first).read_bytes() + b'\n')
            with self.assertRaisesRegex(ValueError, 'differs from the audited source'):
                verify_sources(root)

    def test_incomplete_or_duplicate_manifest_rejected(self):
        rows = (HERE / 'sources.sha256').read_text().splitlines()
        with TemporaryDirectory() as work:
            manifest = Path(work) / 'sources.sha256'
            for variant in ([], rows[1:], rows + rows[:1]):
                with self.subTest(length=len(variant)):
                    manifest.write_text('\n'.join(variant))
                    with self.assertRaisesRegex(ValueError, 'Missing source|duplicate source'):
                        verify_sources(REPO, manifest)

    def test_axiom_and_theorem_set_checks(self):
        reports = [f"'Inv30.{name}' depends on axioms: [propext]" for name in sorted(THEOREMS)]
        verify_axioms('\n'.join(reports))
        with self.assertRaisesRegex(ValueError, 'audit set'):
            verify_axioms('\n'.join(reports[1:]))
        with self.assertRaisesRegex(ValueError, 'Unexpected theorem audit'):
            verify_axioms('\n'.join(reports).replace('propext', 'propext, sorryAx', 1))


if __name__ == '__main__':
    unittest.main()
