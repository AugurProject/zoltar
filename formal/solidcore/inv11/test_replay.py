"""Check live catalogue binding independently of the compiler."""
import unittest

from replay import CLAIM, bind_claim

PROPERTY = f'<div class="invariant-property">{CLAIM}</div>'
ENTRY = f'<details id="inv-11">{PROPERTY}</details>'
CLAIM_SLOT = '<details id="inv-11"><div class="invariant-property">{}</div></details>'


class CatalogueTest(unittest.TestCase):
    def test_live_entry(self):
        bind_claim(ENTRY)

    def test_duplicate_live_entries(self):
        with self.assertRaises(SystemExit):
            bind_claim(ENTRY + ENTRY)

    def test_inert_entries(self):
        for inert in (
            f'<!--{ENTRY}-->',
            f'<template><template>{ENTRY}</template></template>',
        ):
            with self.subTest(inert=inert):
                with self.assertRaises(SystemExit):
                    bind_claim(inert)
                bind_claim(inert + ENTRY)

    def test_textarea_does_not_create_entry(self):
        textarea = f'<textarea>{ENTRY}</textarea>'
        with self.assertRaises(SystemExit):
            bind_claim(textarea)
        bind_claim(textarea + ENTRY)

    def test_script_does_not_supply_claim_text(self):
        with self.assertRaises(SystemExit):
            bind_claim(CLAIM_SLOT.format(f'<script>{CLAIM}</script>'))
        bind_claim(CLAIM_SLOT.format(f'<script>ignored</script>{CLAIM}'))

    def test_inert_content_does_not_supply_claim_text(self):
        for inert in (f'<!--{CLAIM}-->', f'<template>{CLAIM}</template>'):
            with self.subTest(inert=inert):
                with self.assertRaises(SystemExit):
                    bind_claim(CLAIM_SLOT.format(inert))
                bind_claim(CLAIM_SLOT.format(inert + CLAIM))
