"""Mutations of the current auction source or layout must fail the INV-18 binding.

Needs native solc 0.8.39 in SOLC_039 (default solc-0.8.39 on PATH).
"""
import copy
import importlib.util
import os
from pathlib import Path
import shutil
import unittest

SPEC = importlib.util.spec_from_file_location('inv18_current', Path(__file__).with_name('check.py'))
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)
SOLC = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
SOURCE = check.REPO / 'solidity' / check.ENTRY


@unittest.skipUnless(SOLC, 'solc 0.8.39 unavailable')
class Binding(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sources, cls.closure, cls.output = check.compile_current(SOLC)
        cls.layout = cls.output['contracts'][check.ENTRY][check.CONTRACT]['storageLayout']

    def test_current_source_binds(self):
        check.check_pins(self.sources, self.closure)
        check.check_declarations(self.output)
        self.assertEqual(len(check.generated_layouts(self.layout)), 2)

    def rejects(self, old, new, run):
        """Apply one source mutation, run `run(closure, output)` against it, and restore the file."""
        original = SOURCE.read_text()
        self.assertEqual(original.count(old), 1, old)
        try:
            SOURCE.write_text(original.replace(old, new))
            _, closure, output = check.compile_current(SOLC)
            with self.assertRaises(SystemExit):
                run(closure, output)
        finally:
            SOURCE.write_text(original)

    def test_body_mutations_rejected(self):
        for old, new in (
            ("require(opened, 'Auction has not started');", "require(!finalized, 'Auction has not started');"),
            ('if (capacity < before) id = node.left;', 'if (capacity <= before) id = node.left;'),
            ("require(minimumAttoRepPerLot >= minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots');",
             "require(minimumAttoRepPerLot > minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots');"),
            ('return SecurityPoolBoundClones.word(4, BINDING_WORDS);', 'return SecurityPoolBoundClones.word(5, BINDING_WORDS);'),
            ('\t\tbids[bidId].claimed = true;\n\t\tuint256 filledLots', '\t\tbids[bidId].settled = true;\n\t\tuint256 filledLots'),
        ):
            with self.subTest(new=new):
                self.rejects(old, new, lambda closure, output: check.check_declarations(output))

    def test_pin_and_layout_mutations_rejected(self):
        old, new = 'uint256 public bidCount;', 'uint256 public bidCount;\n\tuint256 private spare;'
        self.rejects(old, new, lambda closure, output: check.check_pins(self.sources, closure))
        self.rejects(old, new, lambda closure, output: check.generated_layouts(
            output['contracts'][check.ENTRY][check.CONTRACT]['storageLayout']))
        layout = copy.deepcopy(self.layout)
        node = next(t for t in layout['types'].values() if t.get('label', '').endswith('.Node'))
        next(m for m in node['members'] if m['label'] == 'claimedWinningLots')['offset'] = 0
        with self.assertRaises(SystemExit):
            check.generated_layouts(layout)


if __name__ == '__main__':
    unittest.main()
