"""Regression tests for the publication bindings."""
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from check import AUDITED, CATALOGUE, CLAIM, CONTRACTS, REPO, audit, check_claim, checked_sources, generate_source


class Bindings(unittest.TestCase):
    def setUp(self):
        self.html = (REPO / CATALOGUE).read_text()

    def test_exact_claim_with_unrelated_edit(self):
        changed = self.html.replace('id="inv-48"', 'id="unrelated-edit"')
        self.assertNotEqual(changed, self.html)
        check_claim(changed + '<p>Unrelated catalogue text.</p>')

    def test_changed_claim_fails_even_if_original_appears_elsewhere(self):
        changed = self.html.replace(CLAIM, CLAIM.replace('cannot', 'can'), 1)
        self.assertNotEqual(changed, self.html)
        with self.assertRaisesRegex(ValueError, 'required property'):
            check_claim(changed + f'<p>{CLAIM}</p>')

    def test_duplicate_entry_rejected(self):
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            check_claim(self.html + "<details id='inv-31'></details>")

    def test_script_element_with_duplicate_id_rejected(self):
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            check_claim('<script type="application/json" id="inv-31">{}</script>' + self.html)

    def test_hidden_claim_rejected(self):
        for hidden in ('<div hidden class="invariant-property">', '<section hidden><div class="invariant-property">'):
            with self.subTest(hidden=hidden), self.assertRaisesRegex(ValueError, 'required property'):
                check_claim(f'<details id="inv-31"><p>{CLAIM.replace("cannot", "can")}</p>{hidden}{CLAIM}</div></details>')

    def test_styled_claim_rejected(self):
        for hidden in ('<div style="display:none" class="invariant-property">', '<section style="display:none"><div class="invariant-property">'):
            with self.subTest(hidden=hidden), self.assertRaisesRegex(ValueError, 'required property'):
                check_claim(f'<details id="inv-31"><p>{CLAIM.replace("cannot", "can")}</p>{hidden}{CLAIM}</div></details>')

    def test_stylesheet_cannot_hide_claim(self):
        for selector in ('#inv-31 .invariant-property', '#inv-31 .invariant-details'):
            changed = self.html.replace('</head>', f'<style>{selector} {{ display:none }}</style></head>')
            anchor = '<details class="invariant-entry" id="inv-31">'
            changed = changed.replace(anchor, anchor + '<p>' + CLAIM.replace('cannot', 'can') + '</p>')
            with self.subTest(selector=selector), self.assertRaisesRegex(ValueError, 'required property'):
                check_claim(changed)

    def test_transparent_negation_rejected(self):
        changed = self.html.replace('</head>', '<style>.transparent-negation {opacity:0}</style></head>')
        changed = changed.replace(CLAIM, CLAIM.replace('cannot', 'can<span class="transparent-negation">not</span>'))
        with self.assertRaisesRegex(ValueError, 'required property'):
            check_claim(changed)

    def test_commented_entry_rejected(self):
        check = f'<details id="inv-31"><div class="invariant-property">{CLAIM}</div></details>'
        with self.assertRaisesRegex(ValueError, 'exactly one'):
            check_claim(f'<!-- {check} -->')

    def test_nonbreaking_space_is_part_of_class_name(self):
        with self.assertRaisesRegex(ValueError, 'required property'):
            check_claim(f'<details id="inv-31"><div class="other&#160;invariant-property">{CLAIM}</div></details>')

    def test_plaintext_consumes_remaining_markup(self):
        with self.assertRaises(ValueError):
            check_claim('<plaintext></plaintext>' + self.html)

    def test_inert_entries_rejected(self):
        entry = f'<details id="inv-31"><div class="invariant-property">{CLAIM}</div></details>'
        for tag in ('template', 'script', 'style', 'textarea', 'title', 'noscript'):
            with self.subTest(tag=tag), self.assertRaisesRegex(ValueError, 'exactly one'):
                check_claim(f'<{tag}>{entry}</{tag}>')

    def test_live_entry_with_commented_and_inert_entries(self):
        duplicate = f'<details id="inv-31"><div class="invariant-property">{CLAIM}</div></details>'
        check_claim(f'<!-- {duplicate} --><template>{duplicate}</template>' + self.html)

    def test_live_property_text_decodes_entities_and_ignores_inert_content(self):
        text = CLAIM.replace('cannot', 'can<em>not</em>').replace('’', '&#8217;')
        check_claim(
            "<details id='inv-31'><div class='other invariant-property'>"
            f'{text}<!-- extra --><template><template>extra</template></template>'
            '<script>extra</script><style>extra</style></div></details>'
        )

    def test_commented_property_rejected(self):
        with self.assertRaisesRegex(ValueError, 'required property'):
            check_claim(f'<details id="inv-31"><!-- <div class="invariant-property">{CLAIM}</div> --></details>')

    def test_nested_entry_cannot_supply_property(self):
        with self.assertRaisesRegex(ValueError, 'required property'):
            check_claim(
                '<details id="inv-31"><details>'
                f'<div class="invariant-property">{CLAIM}</div></details></details>'
            )

    def test_source_mutation_rejected(self):
        sources = checked_sources(REPO)
        with TemporaryDirectory() as name:
            root = Path(name)
            for path, contents in sources.items():
                target = root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(contents)
            checked_sources(root)
            path = 'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/utils/math/Math.sol'
            (root / path).write_text(sources[path].replace('function ceilDiv(', 'function alteredCeilDiv('))
            with self.assertRaisesRegex(ValueError, 'Source changed'):
                checked_sources(root)

    def test_allowlist_form_change_rejected(self):
        sources = checked_sources(REPO)
        ledger = CONTRACTS + 'SecurityPoolCapitalLedger.sol'
        changed = dict(sources)
        changed[ledger] = sources[ledger].replace(
            'selector == this.deposit.selector', 'selector == bytes4(0x12345678)', 1)
        self.assertNotEqual(changed[ledger], sources[ledger])
        with self.assertRaisesRegex(ValueError, 'Unexpected report operation allowlist'):
            generate_source(changed, {})

    def test_missing_ledger_or_repeated_row_rejected(self):
        rows = (Path(__file__).parent / 'sources.sha256').read_text().splitlines()
        with TemporaryDirectory() as name:
            manifest = Path(name) / 'sources.sha256'
            manifest.write_text('\n'.join(row for row in rows if 'SecurityPoolCapitalLedger.sol' not in row))
            with self.assertRaisesRegex(ValueError, 'Missing source'):
                checked_sources(REPO, manifest)
            manifest.write_text('\n'.join(rows + rows[:1]))
            with self.assertRaisesRegex(ValueError, 'duplicate source'):
                checked_sources(REPO, manifest)

    def test_unapproved_axiom_rejected(self):
        names = sorted(AUDITED)
        log = '\n'.join(
            f"'Inv31.{name}' does not depend on any axioms" for name in names[1:]
        )
        log += f"\n'Inv31.{names[0]}' depends on axioms: [sorryAx]"
        with self.assertRaisesRegex(ValueError, 'Unexpected axioms'):
            audit(log)

    def test_missing_theorem_audit_rejected(self):
        with self.assertRaisesRegex(ValueError, 'Unexpected theorem audit'):
            audit('')


if __name__ == '__main__':
    unittest.main()
