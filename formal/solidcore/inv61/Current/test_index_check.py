"""Exercise the complete-body index binder against actual compiler ASTs."""

import copy
import os
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import index_check


class IndexBindingTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.projection = index_check.binding.Projection(*index_check.binding.production(
            os.environ.get('SOLC_039', 'solc-0.8.39')))

    def test_current_bodies(self):
        index_check.verify(self.projection)

    def test_rejects_changed_fee_and_path_semantics(self):
        changes = [
            ('node.ethFees - ethAmount', 'ethAmount'),
            ('ethFees - leftEth', 'leftEth'),
            ('ethFees += node.ethFees', 'ethFees = node.ethFees'),
            ('_push(path[--depth])', '_push(path[depth--])'),
            ('leaf.ethFees = 0', 'leaf.ethFees = 1'),
            ('account.ethFees = ethFees', 'account.ethFees = 0'),
            ('ethTotal <= type(uint128).max', 'ethTotal < type(uint128).max'),
        ]
        for before, after in changes:
            with self.subTest(before=before):
                projection = copy.copy(self.projection)
                projection.source = lambda node: self.projection.source(node).replace(before, after)
                with self.assertRaises(SystemExit):
                    index_check.verify(projection)


if __name__ == '__main__':
    unittest.main()
