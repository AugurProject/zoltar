"""Proof model identities must survive unrelated inventory and declaration changes."""

import unittest

from check_contracts import model_namespace


class ModelNamespaces(unittest.TestCase):
    def test_threshold_utility_is_stable_across_inventory_and_contract_order(self):
        path = 'contracts/statoblast/SecurityPoolUtils.sol'
        self.assertEqual(model_namespace(path, 'SecurityPoolUtils', 61, 0),
                         'SolidCore.Solidity.Inv40UtilsGenerated')
        self.assertEqual(model_namespace(path, 'SecurityPoolUtils', 90, 3),
                         'SolidCore.Solidity.Inv40UtilsGenerated')

    def test_existing_math_and_index_harnesses_keep_their_names(self):
        for path, name, expected in (
            ('contracts/trading/test/TwoWayConstantProductMathHarness.sol',
             'TwoWayConstantProductMathHarness', 'Inv32Generated'),
            ('contracts/test/statoblast/CommitmentIndexHarness.sol',
             'InspectableCommitmentIndex', 'Inv01HarnessGenerated'),
        ):
            with self.subTest(path=path):
                self.assertEqual(model_namespace(path, name, 400, 7), f'SolidCore.Solidity.{expected}')

    def test_name_alone_does_not_claim_another_sources_namespace(self):
        self.assertEqual(model_namespace('contracts/Other.sol', 'SecurityPoolUtils', 90, 3),
                         'SolidCore.Solidity.Target90_3')
        self.assertEqual(model_namespace('contracts/statoblast/SecurityPoolUtils.sol', 'Other', 90, 3),
                         'SolidCore.Solidity.Target90_3')


if __name__ == '__main__':
    unittest.main()
