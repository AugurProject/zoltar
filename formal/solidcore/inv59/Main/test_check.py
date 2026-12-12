"""Mutations of the bound sources, catalogue and model that the INV-59 binder must reject."""

from hashlib import sha256
import json
import unittest

import check


class BinderTest(unittest.TestCase):
    def setUp(self):
        self.sources, self.catalogue, self.pins = check.load()
        self.lean = check.lean_text()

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
            check.verify(sources, self.catalogue, pins, self.lean)

    def test_main_passes(self):
        check.verify(self.sources, self.catalogue, self.pins, self.lean)

    def test_unpinned_drift(self):
        sources = dict(self.sources)
        sources[check.SETTLEMENT] += '\n'
        with self.assertRaisesRegex(SystemExit, 'Source drift'):
            check.verify(sources, self.catalogue, self.pins, self.lean)

    def test_catalogue_change(self):
        catalogue = self.catalogue.replace('which alone can withdraw it', 'which can withdraw it', 1)
        self.assertNotEqual(catalogue, self.catalogue)
        with self.assertRaisesRegex(SystemExit, 'inv-59 catalogue property changed'):
            check.verify(self.sources, catalogue, self.pins, self.lean)

    def test_withdraw_without_ledger_check(self):
        self.rejects(check.SETTLEMENT, "require(msg.sender == address(securityPool().capitalLedger(universeId)), 'Only universe capital ledger');",
                     '', 'withdrawCapitalFees statement missing')

    def test_withdraw_for_any_ledger(self):
        self.rejects(check.SETTLEMENT, "capitalLedger(universeId)), 'Only universe", "capitalLedger(0)), 'Only universe",
                     'withdrawCapitalFees statement missing')

    def test_pay_before_clear(self):
        self.rejects(check.SETTLEMENT,
                     'universes[universeId].owedCapitalFeesAttoEth = 0;\n\t\tCollateral.send(collateralToken(), msg.sender, amount);',
                     'Collateral.send(collateralToken(), msg.sender, amount);\n\t\tuniverses[universeId].owedCapitalFeesAttoEth = 0;',
                     '_payCapitalFees statement missing or out of order')

    def test_collect_by_anyone(self):
        self.rejects(check.SETTLEMENT, "require(msg.sender == services, 'Uncollected settlement fees');", '',
                     '_collectFees statement missing')

    def test_second_owed_writer(self):
        self.rejects(check.SETTLEMENT, 'universes[universeId].owedCapitalFeesAttoEth += feesAttoEth;',
                     'universes[universeId].owedCapitalFeesAttoEth += feesAttoEth; universes[0].owedCapitalFeesAttoEth -= 1;',
                     'Unexpected owed-fee writes')

    def test_universe_record_aliased(self):
        self.rejects(check.SETTLEMENT, 'snapshot.earnedFeesAttoEth = feesAttoEth;',
                     'snapshot.earnedFeesAttoEth = feesAttoEth; UniverseSettlement storage alias = universes[0];',
                     'Settlement universe record replaced or aliased')

    def test_extra_settlement_send(self):
        self.rejects(check.SETTLEMENT, 'universes[universeId].owedCapitalFeesAttoEth = 0;',
                     'universes[universeId].owedCapitalFeesAttoEth = 0; Collateral.send(collateralToken(), msg.sender, 1);',
                     'Unexpected settlement collateral sends')

    def test_withdraw_on_zero_payout(self):
        self.rejects(check.STATE, 'if (amount == 0) return;\n\t\t// Earned timed', '// Earned timed',
                     '_sendCollateral statement missing')

    def test_withdraw_other_universe(self):
        self.rejects(check.STATE, 'pool.settlement().withdrawCapitalFees(universeId());',
                     'pool.settlement().withdrawCapitalFees(0);', '_sendCollateral statement missing')

    def test_new_payout_path(self):
        self.rejects(check.LIFECYCLE, "_sendCollateral(recipient, ethAmount);",
                     "_sendCollateral(recipient, ethAmount); _sendCollateral(recipient, 1);", 'Unexpected capital payout paths')

    def test_direct_ledger_send(self):
        self.rejects(check.LEDGER, 'pendingBurnCash = 0;', 'pendingBurnCash = 0; Collateral.send(collateralToken(), msg.sender, 1);',
                     'Capital ledger sends collateral outside _sendCollateral')

    def test_flush_to_caller(self):
        self.rejects(check.LEDGER, '_sendCollateral(Constants.BURN_ADDRESS, amount);', '_sendCollateral(msg.sender, amount);',
                     'flushBurn statement missing')

    def test_flush_without_clear(self):
        self.rejects(check.LEDGER, '\t\tpendingBurnCash = 0;\n', '', 'flushBurn statement missing')

    def test_burn_queue_drained_elsewhere(self):
        self.rejects(check.LEDGER, 'pendingBurnCash += commitmentIndex', 'pendingBurnCash -= 0; pendingBurnCash += commitmentIndex',
                     'Unexpected burn-queue writes')

    def test_burn_address_changed(self):
        self.rejects(check.CONSTANTS, '0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF', '0x000000000000000000000000000000000000dEaD',
                     'Burn address differs')

    def test_unassigned_not_queued(self):
        self.rejects(check.LEDGER, 'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);',
                     'commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);', '_creditEarnings statement missing')

    def test_index_returns_assigned(self):
        self.rejects(check.INDEX, 'return ethAmount - assignedEth;', 'return assignedEth;',
                     'creditProportionalFees statement missing')

    def test_earnings_not_cleared(self):
        self.rejects(check.LIFECYCLE, 'owner.feesAttoEth = 0;', '', 'claimEarnings statement missing')

    def test_extra_earnings_writer(self):
        self.rejects(check.REPAIR, 'account.feesAttoEth += ethFees;', 'account.feesAttoEth += ethFees; account.feesAttoEth -= 1;',
                     'Unexpected owner-earnings writes')

    def test_transfer_unchecked(self):
        self.rejects(check.COLLATERAL, "require(token.balanceOf(to) == beforeBalance + amount && token.balanceOf(address(this)) + amount == beforeSender, 'Collateral transfer amount mismatch');",
                     '', 'Collateral.send statement missing')

    def test_ledger_reregistered(self):
        self.rejects(check.POOL, "require(address(capitalLedger[child]) == address(0), 'Child already prepared');", '',
                     'prepareForkChild statement missing')

    def test_second_registry_writer(self):
        self.rejects(check.POOL, 'capitalLedger[universeId] = capital;', 'capitalLedger[universeId] = capital; capitalLedger[0] = capital;',
                     'Unexpected capital ledger registry writes')

    def test_model_burn_address(self):
        with self.assertRaisesRegex(SystemExit, 'Burn address differs'):
            check.verify(self.sources, self.catalogue, self.pins, self.lean.replace('0xDeaDbeef', '0xDeaDbeee', 1))


if __name__ == '__main__':
    unittest.main()
