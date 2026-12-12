"""Mutations of the current auction's cursor must fail the INV-21 binding.

Every mutation is applied to an in-memory copy of the source; no repository file is
written. Needs native solc 0.8.39 in SOLC_039 (default solc-0.8.39 on PATH).
"""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

SPEC = importlib.util.spec_from_file_location('inv21_check', Path(__file__).with_name('check.py'))
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)
sys.path.insert(0, str(check.PACKAGE.parent / 'shared'))
from main_sources import main_compiler_sources  # noqa: E402

SOLC = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
PROFILE = main_compiler_sources(check.REPO / 'solidity')
SOURCE = PROFILE[check.AUCTION]


def ast_of(source):
    sources = dict(PROFILE, **{check.AUCTION: source})
    payload = {'language': 'Solidity', 'sources': {k: {'content': v} for k, v in sources.items()},
               'settings': {'outputSelection': {check.AUCTION: {'': ['ast']}}}}
    output = json.loads(subprocess.check_output([SOLC, '--standard-json'], input=json.dumps(payload), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    assert not errors, errors
    return output['sources'][check.AUCTION]['ast']


@unittest.skipUnless(SOLC, 'solc 0.8.39 unavailable')
class Cursor(unittest.TestCase):
    def test_current_source_binds(self):
        check.check_cursor(ast_of(SOURCE), SOURCE)

    def test_cursor_mutations_rejected(self):
        for old, new in (
            ('if (end > cutoff && !bids[id].claimed && _acceptedPrefix(end) > _acceptedPrefix(before)) return id;',
             'if (end > cutoff && !bids[id].settled && _acceptedPrefix(end) > _acceptedPrefix(before)) return id;'),
            ('if (end > cutoff && !bids[id].claimed && _acceptedPrefix(end) > _acceptedPrefix(before)) return id;',
             'if (end >= cutoff && !bids[id].claimed && _acceptedPrefix(end) > _acceptedPrefix(before)) return id;'),
            ('return _acceptedPrefix(start + node.subtreeLots) - _acceptedPrefix(start) - node.claimedWinningLots;',
             'return _acceptedPrefix(start + node.subtreeLots) - _acceptedPrefix(start);'),
            ('uint256 cutoff = afterBidId == 0 ? 0 : _bidPrefix(afterBidId) + bids[afterBidId].lots;',
             'uint256 cutoff = afterBidId == 0 ? 0 : _bidPrefix(afterBidId);'),
        ):
            with self.subTest(new=new):
                self.assertEqual(SOURCE.count(old), 1, old)
                mutated = SOURCE.replace(old, new)
                with self.assertRaises(SystemExit):
                    check.check_cursor(ast_of(mutated), mutated)


if __name__ == '__main__':
    unittest.main()
