"""Mutations of the current auction must fail the INV-51 binding.

Every mutation is applied to an in-memory copy of the source; no repository file is
written. Needs native solc 0.8.39 in SOLC_039 (default solc-0.8.39 on PATH).
"""
import copy
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import unittest

SPEC = importlib.util.spec_from_file_location('inv51_check', Path(__file__).with_name('check.py'))
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)
sys.path.insert(0, str(check.PACKAGE.parent / 'shared'))
from main_sources import main_compiler_sources  # noqa: E402

SOLC = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
KEY = check.ENTRY.removeprefix('solidity/')
PROFILE = main_compiler_sources(check.REPO / 'solidity')
SOURCE = PROFILE[KEY]


def compile_with(source):
    sources = dict(PROFILE, **{KEY: source})
    payload = {'language': 'Solidity', 'sources': {k: {'content': v} for k, v in sources.items()},
               'settings': {'outputSelection': {KEY: {'': ['ast'], check.CONTRACT: ['storageLayout']}}}}
    output = json.loads(subprocess.check_output([SOLC, '--standard-json'], input=json.dumps(payload), text=True))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    assert not errors, errors
    return output


@unittest.skipUnless(SOLC, 'solc 0.8.39 unavailable')
class Binding(unittest.TestCase):
    def test_current_source_binds(self):
        output = compile_with(SOURCE)
        check.check_tree_statements(output['sources'][KEY]['ast'], SOURCE)
        check.check_layout(output['contracts'][KEY][check.CONTRACT]['storageLayout'])

    def rejects(self, old, new):
        self.assertEqual(SOURCE.count(old), 1, old)
        mutated = SOURCE.replace(old, new)
        output = compile_with(mutated)
        with self.assertRaises(SystemExit):
            check.check_tree_statements(output['sources'][KEY]['ast'], mutated)
            check.check_layout(output['contracts'][KEY][check.CONTRACT]['storageLayout'])

    def test_claim_path_mutations_rejected(self):
        for old, new in (
            ('nodes[id].claimedWinningLots += _amount128(filledLots);',
             'nodes[id].claimedWinningLots += _amount128(filledLots + 1);'),
            ('id = _before(bidId, id) ? nodes[id].left : nodes[id].right;',
             'id = _before(id, bidId) ? nodes[id].left : nodes[id].right;'),
            ('\t\tif (filledLots == 0) return position;\n', ''),
            ('\t\tif (position.claimed) return position;\n', ''),
        ):
            with self.subTest(new=new):
                self.rejects(old, new)

    def test_tree_mutations_rejected(self):
        for old, new in (
            ('node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 1;',
             'node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 2;'),
            ('return first < second || (first == second && a < b);',
             'return first < second || (first == second && a > b);'),
            ('if (nodes[node.left].height > nodes[node.right].height + 1) {',
             'if (nodes[node.left].height > nodes[node.right].height + 2) {'),
        ):
            with self.subTest(new=new):
                self.rejects(old, new)

    def test_census_mutations_rejected(self):
        anchor = '\tfunction bidPosition(uint256 bidId)'
        for extra in (
            '\tfunction drop(uint256 id) external {\n\t\tnodes[id].claimedWinningLots = 0;\n\t}\n\n',
            '\tfunction drop(uint256 id) external {\n\t\tNode storage row = nodes[id];\n\t\trow.subtreeLots = 0;\n\t}\n\n',
            '\tfunction reroot(uint96 id) external {\n\t\troot = id;\n\t}\n\n',
        ):
            with self.subTest(extra=extra):
                self.rejects(anchor, extra + anchor)

    def test_layout_mutation_rejected(self):
        output = compile_with(SOURCE)
        layout = copy.deepcopy(output['contracts'][KEY][check.CONTRACT]['storageLayout'])
        node = next(t for t in layout['types'].values() if t.get('label', '').endswith('.Node'))
        next(m for m in node['members'] if m['label'] == 'claimedWinningLots')['offset'] = 0
        with self.assertRaises(SystemExit):
            check.check_layout(layout)


if __name__ == '__main__':
    unittest.main()
