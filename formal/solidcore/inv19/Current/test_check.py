"""Reject source mutations that would change the INV-19 proceeds projection."""

import os
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check  # noqa: E402

AUCTION = check.AUCTION
SOLC = os.environ.get('SOLC_039', 'solc')
MUTATIONS = {
    'excess burn amount': (AUCTION, 'result.raisedAttoEth - shortfall);', 'result.raisedAttoEth - shortfall - 1);'),
    'burn recipient': (AUCTION, 'Constants.BURN_ADDRESS, result.raisedAttoEth - shortfall', 'authority, result.raisedAttoEth - shortfall'),
    'delivered cap': (AUCTION, 'result.raisedAttoEth = shortfall;', 'result.raisedAttoEth = shortfall + 0;'),
    'shortfall word': (AUCTION, 'return SecurityPoolBoundClones.word(5, BINDING_WORDS);', 'return SecurityPoolBoundClones.word(4, BINDING_WORDS);'),
    'gross product': (AUCTION, 'result.raisedAttoEth = result.filledLots * lotAttoEth;', 'result.raisedAttoEth = result.filledLots * repGrid;'),
}


class Mutations(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sources = check.main_compiler_sources(check.REPO / 'solidity')

    def test_unmutated_binds(self):
        check.bind(self.sources, check.compile_sources(SOLC, self.sources))

    def test_mutations_rejected(self):
        for label, (path, old, new) in MUTATIONS.items():
            with self.subTest(label):
                sources = dict(self.sources)
                self.assertEqual(sources[path].count(old), 1, label)
                sources[path] = sources[path].replace(old, new)
                with self.assertRaises(SystemExit):
                    check.bind(sources, check.compile_sources(SOLC, sources))


if __name__ == '__main__':
    unittest.main()
