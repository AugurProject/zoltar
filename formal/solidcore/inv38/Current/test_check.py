"""Reject source mutations at the LP ledger's audited ownership and layout boundaries."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('trading38_check', Path(__file__).with_name('check.py'))
CHECK = importlib.util.module_from_spec(spec)
spec.loader.exec_module(CHECK)
REPO = Path(__file__).resolve().parents[4]


def function(output, owner, name):
    contract = next(n for s in output['sources'].values() for n in s['ast']['nodes']
                    if n.get('nodeType') == 'ContractDefinition' and n.get('name') == owner)
    return next(n for n in contract['nodes'] if n['nodeType'] == 'FunctionDefinition' and n['name'] == name)


class Census(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.output, cls.closure = CHECK.source_output(REPO, Path(os.environ['SOLC_039']))

    def test_pinned_current_source_passes(self):
        self.assertEqual(len(self.closure), 89)
        functions, writes = CHECK.check(self.output)
        self.assertGreater(functions, 20)
        self.assertGreaterEqual(writes, 4)

    def test_compiler_payloads_are_pinned(self):
        import main_sources
        original = CHECK.subprocess.check_output

        def compiler_output(args, **kwargs):
            if '--standard-json' in args:
                return json.dumps(self.output)
            if '--version' in args:
                return 'Version: 0.8.39+commit.ce47f2c8.Linux.g++'
            return original(args, **kwargs)

        for path in ('@openzeppelin/contracts/interfaces/IERC165.sol', CHECK.PAIR):
            with self.subTest(path=path):
                profile = main_sources.main_compiler_sources(REPO / 'solidity')
                self.assertIn(path, self.closure)
                profile[path] += '\n'
                with patch.object(main_sources, 'main_compiler_sources', return_value=profile), \
                        patch.object(CHECK.subprocess, 'check_output', side_effect=compiler_output):
                    with self.assertRaisesRegex(SystemExit, 'Compiler input drift'):
                        CHECK.source_output(REPO, Path(os.environ['SOLC_039']))

    def test_vendor_alias_backing_bytes_are_pinned(self):
        target = REPO / 'solidity/contracts/statoblast/openOracle/openzeppelin/contracts/interfaces/IERC165.sol'
        read_bytes = Path.read_bytes
        original = CHECK.subprocess.check_output

        def changed_backing(path):
            value = read_bytes(path)
            return value + b'\n' if path == target else value

        def compiler_output(args, **kwargs):
            if '--standard-json' in args:
                return json.dumps(self.output)
            if '--version' in args:
                return 'Version: 0.8.39+commit.ce47f2c8.Linux.g++'
            return original(args, **kwargs)

        with patch.object(Path, 'read_bytes', new=changed_backing), \
                patch.object(CHECK.subprocess, 'check_output', side_effect=compiler_output):
            with self.assertRaisesRegex(SystemExit, 'Source drift'):
                CHECK.source_output(REPO, Path(os.environ['SOLC_039']))

    def test_extra_lp_writer_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        update = function(mutant, 'ERC20', '_update')
        assignment = next(n for n in CHECK.walk(update['body']) if n.get('nodeType') == 'Assignment')
        function(mutant, 'TwoWayConstantProductPair', 'sync')['body']['statements'].append(
            {'nodeType': 'ExpressionStatement', 'expression': copy.deepcopy(assignment)})
        with self.assertRaisesRegex(SystemExit, 'balance/supply writers'):
            CHECK.check(mutant)

    def test_removed_initializer_mint_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        fn = function(mutant, 'TwoWayConstantProductPair', 'initialize')
        fn['body']['statements'] = [s for s in fn['body']['statements']
                                    if not any(n.get('nodeType') == 'Identifier' and n.get('name') == '_mint'
                                               for n in CHECK.walk(s))]
        with self.assertRaisesRegex(SystemExit, 'mint sites'):
            CHECK.check(mutant)

    def test_assembly_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        function(mutant, 'TwoWayConstantProductPair', 'sync')['body']['statements'].append({'nodeType': 'InlineAssembly'})
        with self.assertRaisesRegex(SystemExit, 'Assembly'):
            CHECK.check(mutant)

    def test_storage_alias_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        function(mutant, 'TwoWayConstantProductPair', 'sync')['body']['statements'].append(
            {'nodeType': 'VariableDeclaration', 'storageLocation': 'storage'})
        with self.assertRaisesRegex(SystemExit, 'Storage alias'):
            CHECK.check(mutant)

    def test_delegatecall_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        function(mutant, 'TwoWayConstantProductPair', 'sync')['body']['statements'].append(
            {'nodeType': 'FunctionCall', 'expression': {'memberName': 'delegatecall'}})
        with self.assertRaisesRegex(SystemExit, 'Delegatecall'):
            CHECK.check(mutant)

    def test_supply_slot_change_is_rejected(self):
        mutant = copy.deepcopy(self.output)
        contract = mutant['contracts'][CHECK.PAIR]['TwoWayConstantProductPair']
        next(v for v in contract['storageLayout']['storage'] if v['label'] == '_totalSupply')['slot'] = '7'
        with self.assertRaisesRegex(SystemExit, 'LP layout'):
            CHECK.check(mutant)


if __name__ == '__main__':
    unittest.main()
