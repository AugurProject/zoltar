"""Check the current auction source, compiled layout, and INV-51 Lean proofs."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

REVISION = '7ad187b0c26c5ebc929765877f406ed6d741e488'
CONTRACT = 'SecurityPoolUniformPriceRepairAuction'
ENTRY = f'solidity/contracts/statoblast/{CONTRACT}.sol'
CATALOGUE = 'docs/reference/invariants.html'
IMPORT = re.compile(r'^import\s+[^;]*?["\']([^"\']+)["\']\s*;', re.MULTILINE)
PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[2]
MODULES = ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored', 'History', 'Checked')
AUDIT = (
    'maximum_height', 'exact_cutoff', 'insert_growth', 'insert_entries', 'insert_weight',
    'insert_ordered', 'encoded_insert', 'refresh_widths', 'rotation_weights',
    'submission_weight_guard', 'submit_preserves', 'reachable_invariant', 'catalogue',
)
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    require(PR3.matches(path, expected, actual), f'{path} differs from {REVISION}')
    return actual.decode()


def check_tree_statements(ast, source):
    owner, = [node for node in ast['nodes']
              if node['nodeType'] == 'ContractDefinition' and node['name'] == CONTRACT]
    functions = {node['name']: node for node in owner['nodes']
                 if node['nodeType'] == 'FunctionDefinition'}
    source = source.encode()

    def statement(node):
        start, length, _ = map(int, node['src'].split(':'))
        return ' '.join(source[start:start + length].decode().strip().rstrip(';').split())

    def statements(name):
        return [statement(node) for node in functions[name]['body']['statements']]

    for side, pivot, name in [('right', 'left', '_rotateLeft'), ('left', 'right', '_rotateRight')]:
        require(statements(name) == [
            f'pivot = nodes[id].{side}',
            f'nodes[id].{side} = nodes[pivot].{pivot}',
            f'nodes[pivot].{pivot} = id',
            '_refresh(id)', '_refresh(pivot)',
        ], f'Unexpected {name} tree effects')

    require(statements('_insert') == [
        'if (id == 0) return added',
        'Node storage node = nodes[id]',
        'if (_before(added, id)) node.left = _insert(node.left, added); else node.right = _insert(node.right, added)',
        '_refresh(id)',
        'if (nodes[node.left].height > nodes[node.right].height + 1) { if (!_before(added, node.left)) node.left = _rotateLeft(node.left); return _rotateRight(id); }',
        'if (nodes[node.right].height > nodes[node.left].height + 1) { if (_before(added, node.right)) node.right = _rotateRight(node.right); return _rotateLeft(id); }',
        'return id',
    ], 'Unexpected _insert control flow')
    require(statements('_before') == [
        'uint256 first = bids[a].minimumAttoRepPerLot',
        'uint256 second = bids[b].minimumAttoRepPerLot',
        'return first < second || (first == second && a < b)',
    ], 'Unexpected key order')
    require(statements('_refresh') == [
        'Node storage node = nodes[id]',
        'uint8 leftHeight = nodes[node.left].height',
        'uint8 rightHeight = nodes[node.right].height',
        'node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 1',
        'node.subtreeLots = _amount128(uint256(nodes[node.left].subtreeLots) + bids[id].lots + nodes[node.right].subtreeLots)',
    ], 'Unexpected height or weight refresh')
    require(statements('_amount128') == [
        "require(value <= type(uint128).max, 'Auction amount exceeds the supported range')",
        'return uint128(value)',
    ], 'Unexpected checked weight conversion')
    submission = statements('submitBid')
    require("require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted')" in submission,
            'Missing uint96 bid cap')
    require(submission[-7:-2] == [
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: bidder, settled: false, feesRemoved: false, lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot})',
        'nodes[bidId].height = 1',
        'nodes[bidId].subtreeLots = _amount128(lots)',
        'root = _insert(root, uint96(bidId))',
    ], 'Unexpected bid, leaf, or root write')


def source_check(solc):
    contract_input = {}
    todo = [ENTRY]
    while todo:
        path = todo.pop()
        if path in contract_input:
            continue
        source = pinned(path)
        contract_input[path] = {'content': source}
        for dependency in IMPORT.findall(source):
            require(dependency.startswith('.'), f'Unexpected import in {path}: {dependency}')
            resolved = (REPO / Path(path).parent / dependency).resolve()
            todo.append(resolved.relative_to(REPO).as_posix())

    catalogue = pinned(CATALOGUE)
    text = catalogue.split('id="inv-51">', 1)[1].split('</details>', 1)[0]
    require('2⁹⁶−1' in text and 'at most 137, with a leaf at height one' in text,
            'Unexpected INV-51 catalogue entry')
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.35+commit.47b9dedd' in version, 'Expected native solc 0.8.35+commit.47b9dedd')
    payload = {
        'language': 'Solidity',
        'sources': contract_input,
        'settings': {'outputSelection': {ENTRY: {'': ['ast'], CONTRACT: ['storageLayout']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(payload), text=True
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    check_tree_statements(output['sources'][ENTRY]['ast'], contract_input[ENTRY]['content'])
    layout = output['contracts'][ENTRY][CONTRACT]['storageLayout']
    variables = {field['label']: field for field in layout['storage']}
    types = layout['types']

    def fields(items):
        return {f['label']: (int(f['slot']), f['offset'], types[f['type']]['label']) for f in items}

    def mapping_fields(name):
        return fields(types[types[variables[name]['type']]['value']]['members'])

    expected = {
        'bidCount': (8, 0, 'uint256'),
        'bids': (15, 0, 'mapping(uint256 => struct SecurityPoolUniformPriceRepairAuction.Bid)'),
        'nodes': (17, 0, 'mapping(uint256 => struct SecurityPoolUniformPriceRepairAuction.Node)'),
        'root': (18, 0, 'uint96'),
    }
    storage = fields(layout['storage'])
    require(all(storage.get(name) == spec for name, spec in expected.items()),
            f'Unexpected auction storage layout: {storage}')
    require(mapping_fields('nodes') == {
        'left': (0, 0, 'uint96'), 'right': (0, 12, 'uint96'), 'height': (0, 24, 'uint8'),
        'subtreeLots': (1, 0, 'uint128'), 'removedLots': (1, 16, 'uint128'),
        'pendingAttoEth': (2, 0, 'uint128'), 'ownedAttoEth': (2, 16, 'uint128'),
    }, 'Unexpected Node layout')
    require(mapping_fields('bids') == {
        'bidder': (0, 0, 'address'), 'settled': (0, 20, 'bool'),
        'feesRemoved': (0, 21, 'bool'), 'lots': (1, 0, 'uint256'),
        'minimumAttoRepPerLot': (2, 0, 'uint256'),
    }, 'Unexpected Bid layout')
    print(f'PASS: pinned catalogue, {len(contract_input)} Solidity inputs, compiled tree statements and layout', flush=True)


def proof_check(lean):
    version = subprocess.check_output([lean, '--version'], text=True)
    require('version 4.36.0,' in version, 'Expected Lean 4.36.0')
    with tempfile.TemporaryDirectory(prefix='inv51-') as directory:
        work = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(work))
        for module in MODULES:
            name = f'Inv51{module}'
            source = (PACKAGE / f'{name}.lean').read_text()
            require(not re.search(r'\b(sorry|admit|axiom)\b', source), f'Proof hole in {name}')
            (work / f'{name}.lean').write_text(source)
            subprocess.run([lean, '-o', f'{name}.olean', f'{name}.lean'],
                           cwd=work, env=env, check=True)
        (work / 'Audit.lean').write_text(
            'import Inv51Checked\n' + ''.join(f'#print axioms Inv51.{name}\n' for name in AUDIT)
        )
        result = subprocess.check_output([lean, 'Audit.lean'], cwd=work, env=env, text=True)
        for name in AUDIT:
            match = re.search(
                rf"'Inv51\.{name}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)",
                result,
            )
            require(match is not None, f'Missing axiom audit for {name}')
            used = set((match[1] or '').split(', ')) - {''}
            require(used <= AXIOMS, f'Unexpected axioms for {name}: {used - AXIOMS}')
        print(f'PASS: {len(MODULES)} current proof modules and {len(AUDIT)} theorem axiom audits')


if __name__ == '__main__':
    source_check(os.environ.get('SOLC_035', 'solc'))
    proof_check(os.environ.get('LEAN', 'lean'))
