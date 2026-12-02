import unittest
from pathlib import Path

from bind_source import CLAIM, bind_catalogue


class ClaimBindingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).resolve().parents[3]
        cls.html = (root / 'docs/reference/invariants.html').read_text()

    def test_exact_claim(self):
        bind_catalogue(self.html)

    def test_unrelated_doc_edit(self):
        bind_catalogue(self.html.replace('id="inv-45"', 'id="inv-45" data-edited="yes"'))

    def test_entry_metadata_can_change(self):
        html = self.html.replace('id="inv-46">', 'id="inv-46" data-edited="yes">')
        bind_catalogue(html)

    def test_claim_edit_rejected_even_if_original_appears_outside_entry(self):
        edited = self.html.replace(CLAIM, CLAIM.replace('cannot lower', 'may lower'))
        with self.assertRaisesRegex(ValueError, 'required property changed'):
            bind_catalogue(edited + f'<aside>{CLAIM}</aside>')

    def test_duplicate_anchor_rejected(self):
        with self.assertRaisesRegex(ValueError, 'one closed INV-46'):
            bind_catalogue(self.html + '<details id="inv-46"></details>')


if __name__ == '__main__':
    unittest.main()
