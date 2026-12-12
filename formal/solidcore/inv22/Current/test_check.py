"""Mutations of the bound sources that the INV-22/INV-61 binder must reject."""

from hashlib import sha256
import json
import unittest

import check

DELEGATE, STATE = check.DELEGATE, check.STATE


def load():
    pins = json.loads((check.HERE / 'pins.json').read_text())
    catalogue = (check.ROOT / 'docs/reference/invariants.html').read_text()
    sources = {k: v for k, v in check.main_compiler_sources(check.ROOT / 'solidity').items() if not k.startswith('@')}
    return sources, catalogue, pins


class BinderTest(unittest.TestCase):
    def setUp(self):
        self.sources, self.catalogue, self.pins = load()

    def mutated(self, path, old, new):
        sources = dict(self.sources)
        self.assertEqual(sources[path].count(old), 1, old)
        sources[path] = sources[path].replace(old, new)
        pins = json.loads(json.dumps(self.pins))
        if path in pins['sources']:
            pins['sources'][path] = sha256(sources[path].encode()).hexdigest()
        return sources, pins

    def rejects(self, path, old, new, message):
        sources, pins = self.mutated(path, old, new)
        with self.assertRaisesRegex(SystemExit, message):
            check.verify(sources, self.catalogue, pins)

    def test_main_passes(self):
        check.verify(self.sources, self.catalogue, self.pins)

    def test_floor_moved_before_remainder(self):
        self.rejects(DELEGATE, 'cohort.feesPerLotRemainder = scaled % cohort.remainingLots;',
                     'cohort.feesPerLotRemainder = 0;', 'claimBid statement')

    def test_payment_rounds_up(self):
        self.rejects(DELEGATE, 'uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;',
                     'uint256 ethFees = (bid.filledLots * cohort.feesPerLot + 1) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;',
                     'claimBid statement')

    def test_preview_skips_pending(self):
        self.rejects(DELEGATE, 'if (aggregate.ethFees != 0)', 'if (false)', 'preview statement')

    def test_dust_credited_to_an_account(self):
        self.rejects(DELEGATE, '\tfunction _repairAuction(',
                     '\tfunction _sweepDust(address to) private {\n\t\towners[to].account.feesAttoEth += '
                     'repairAuctionCohort.unallocatedFeesAttoEth;\n\t}\n\tfunction _repairAuction(',
                     'unallocated-fee references')

    def test_extra_accumulator_writer(self):
        self.rejects(DELEGATE, 'cohort.remainingLots -= bid.filledLots;',
                     'cohort.remainingLots -= bid.filledLots; cohort.feesPerLot = 0;', 'accumulator writes')

    def test_scale_changed(self):
        self.rejects(STATE, 'REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18;', 'REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e9;',
                     'per-lot scale')

    def test_source_pin(self):
        sources = dict(self.sources)
        sources[DELEGATE] = sources[DELEGATE] + '\n'
        with self.assertRaisesRegex(SystemExit, 'Source drift'):
            check.verify(sources, self.catalogue, self.pins)


if __name__ == '__main__':
    unittest.main()
