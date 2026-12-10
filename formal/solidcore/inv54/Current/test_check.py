"""Mutations of the current auction must fail the INV-54 binding.

Every mutation is applied to an in-memory copy of the source; no repository file is
written. Needs native solc 0.8.39 in SOLC_039 (default solc-0.8.39 on PATH).
"""
import copy
import importlib.util
import os
from pathlib import Path
import shutil
import unittest

SPEC = importlib.util.spec_from_file_location('inv54_current', Path(__file__).with_name('check.py'))
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)
SOLC = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
PATH = 'solidity/' + check.ENTRY
SOURCE = (check.REPO / PATH).read_text()


@unittest.skipUnless(SOLC, 'solc 0.8.39 unavailable')
class Binding(unittest.TestCase):
    def test_current_source_binds(self):
        self.assertEqual(len(check.bind(SOLC)), 2)

    def rejects(self, old, new, run=None):
        self.assertEqual(SOURCE.count(old), 1, old)
        files, output = check.compile_current(SOLC, {PATH: SOURCE.replace(old, new)})
        with self.assertRaises(SystemExit):
            if run:
                run(files, output)
            else:
                check.check_contract(output, files[PATH].decode())

    def test_body_mutations_rejected(self):
        for old, new in (
            ('if (_bidPrefix(bidId) < capacity) return 0;', 'if (_bidPrefix(bidId) <= capacity) return 0;'),
            ('Math.min(targetLots, inventoryAttoRep() / bid.minimumAttoRepPerLot)',
             'Math.min(targetLots, maximumBidAttoRepPerLot / bid.minimumAttoRepPerLot)'),
            ('if (finalized || bid.bidder == address(0) || bid.settled) return 0;',
             'if (finalized || bid.bidder == address(0)) return 0;'),
            ("require(bid.settled, 'Auction has not been finalized');",
             "require(!bid.settled, 'Auction has not been finalized');"),
            ('return first < second || (first == second && a < b);', 'return first < second || (first == second && a > b);'),
            ('return Math.min(rawLots, clearing.filledLots);', 'return Math.min(rawLots, clearing.filledLots + 1);'),
            ('result = _clear(eligible ? targetLots : 0, floorAttoRepPerLot);',
             'result = _clear(eligible ? targetLots : 1, floorAttoRepPerLot);'),
            ('\t\tbid.settled = true;\n\t\temit BidSettled', '\t\tbid.settled = true;\n\t\tbid.lots = 0;\n\t\temit BidSettled'),
        ):
            with self.subTest(new=new):
                self.rejects(old, new)

    def test_census_mutations_rejected(self):
        anchor = '\tfunction bidPosition(uint256 bidId)'
        for extra in (
            '\tfunction reopen() external {\n\t\tfinalized = false;\n\t}\n\n',
            '\tfunction resize(uint256 lots) external {\n\t\ttargetLots = lots;\n\t}\n\n',
            '\tfunction drop(uint256 bidId) external {\n\t\tNode storage node = nodes[bidId];\n\t\tnode.subtreeLots = 0;\n\t}\n\n',
        ):
            with self.subTest(extra=extra):
                self.rejects(anchor, extra + anchor)

    def test_pin_and_layout_mutations_rejected(self):
        self.rejects('Each bid settles once, so it pays at most once.', 'Each bid settles once.',
                     lambda files, output: check.check_pins(files))
        old, new = 'uint256 public bidCount;', 'uint256 public bidCount;\n\tuint256 private spare;'
        self.rejects(old, new, lambda files, output: check.INV18.generated_layouts(
            output['contracts'][check.ENTRY][check.CONTRACT]['storageLayout']))
        _, output = check.compile_current(SOLC)
        layout = copy.deepcopy(output['contracts'][check.ENTRY][check.CONTRACT]['storageLayout'])
        bid = next(t for t in layout['types'].values() if t.get('label', '').endswith('.Bid'))
        next(m for m in bid['members'] if m['label'] == 'settled')['offset'] = 21
        with self.assertRaises(SystemExit):
            check.INV18.generated_layouts(layout)


if __name__ == '__main__':
    unittest.main()
