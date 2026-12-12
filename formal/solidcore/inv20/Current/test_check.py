"""Reject source mutations that would change the INV-20 closing, reporting or choice timing."""

import os
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check  # noqa: E402

A, C = check.AUCTION, check.COORDINATOR
SOLC = os.environ.get('SOLC_039', 'solc')
MUTATIONS = {
    'close instant': (A, 'deadline - feed.lastSettlementTimestamp() <= 1 days', 'block.timestamp - feed.lastSettlementTimestamp() <= 1 days'),
    'fresh quote at close': (A, '_fundedQuote(feed, deadline, ALLOW_EXPIRED_QUOTE)', '_fundedQuote(feed, deadline, REQUIRE_FRESH_QUOTE)'),
    'fork read in finalize': (A, 'finalized = true;\n\t\tif (opened) {', 'finalized = true;\n\t\tuint256 childForkTime = block.timestamp;\n\t\tif (opened && childForkTime != 0) {'),
    'close word': (A, 'function closesAt() public view returns (uint256) {\n\t\treturn SecurityPoolBoundClones.word(3, BINDING_WORDS);',
                   'function closesAt() public view returns (uint256) {\n\t\treturn SecurityPoolBoundClones.word(2, BINDING_WORDS);'),
    'reporting cutoff': (C, 'return block.timestamp < _recapitalizationDeadline(branch.parent);', 'return block.timestamp <= _recapitalizationDeadline(branch.parent);'),
    'choice window anchor': (C, 'return Math.max(forkTime, clock.wallAnchor) + FORK_CHOICE_TIME;', 'return forkTime + FORK_CHOICE_TIME;'),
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
