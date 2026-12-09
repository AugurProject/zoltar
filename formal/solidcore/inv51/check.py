"""Check the current auction source, compiled layout, and INV-51 Lean proofs on main."""

import html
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

REVISION = '4e35331bccf864d51559617cd82986ab517b20bc'
CONTRACT = 'SecurityPoolRepairAuction'
ENTRY = f'solidity/contracts/statoblast/{CONTRACT}.sol'
CATALOGUE = 'docs/reference/invariants.html'
# The INV-51 property at main, verbatim after whitespace normalization.
CLAIM = (
    'Every auction bid tree node has stored height 1 + max(leftHeight,rightHeight), children '
    'differing by at most one level, and subtree lots equal to left lots plus its own plus right lots. '
    'After finalization, its claimed winning lots equal the filled lots of the claimed bids in its '
    'subtree. Its traversal is ordered by minimum REP and then bid ID. The height of a valid tree of '
    'at most 2⁹⁶−1 bid IDs is at most 137, with a leaf at height one.'
)
PACKAGE = Path(__file__).resolve().parent
REPO = PACKAGE.parents[2]
MODULES = ('Height', 'Rotations', 'Order', 'Insert', 'Traversal', 'Stored', 'History', 'Checked', 'Claims')
AUDIT = (
    'maximum_height', 'exact_cutoff', 'insert_growth', 'insert_entries', 'insert_weight',
    'insert_ordered', 'encoded_insert', 'refresh_widths', 'rotation_weights',
    'submission_weight_guard', 'submit_preserves', 'reachable_invariant', 'catalogue',
    'walk_matches', 'claims_match',
)
AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
# Every storage write in the function bodies, by function and normalized target. The
# reentrancy modifier writes only `entered`. A new writer or changed target fails the check.
WRITES = {
    'initialize': {'lotAttoEth', 'repGrid', 'targetLots', 'collateralToken', 'capital',
                   'securityMultiplierBps', 'minimumLotAttoEth'},
    'open': {'targetLots', 'lotAttoEth', 'openingConservativePrice', 'minimumCollateralAttoRepPerLot',
             'maximumBidAttoRepPerLot', 'opened'},
    'submitBid': {'depositedAttoEth', 'bidCount', 'bids[bidId]', 'nodes[bidId].height',
                  'nodes[bidId].subtreeLots', 'root'},
    'finalize': {'finalized', 'clearing'},
    'claimBid': {'bids[bidId].claimed', 'nodes[id].claimedWinningLots'},
    'refundBid': {'bid.settled'},
    '_refresh': {'node.height', 'node.subtreeLots'},
    '_rotateLeft': {'nodes[id].right', 'nodes[pivot].left'},
    '_rotateRight': {'nodes[id].left', 'nodes[pivot].right'},
    '_insert': {'node.left', 'node.right'},
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{REVISION}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    require(PR3.matches(path, expected, actual), f'{path} differs from {REVISION}')
    return actual.decode()


def check_claim(catalogue):
    entry = re.search(r'<details[^>]*id="inv-51".*?<div class="invariant-property">(.*?)</div>',
                      catalogue, re.S)
    require(entry is not None, 'Missing INV-51 catalogue entry')
    text = ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entry[1])).split())
    text = text.replace('2 96 −1', '2⁹⁶−1').replace('296−1', '2⁹⁶−1')
    require(text == CLAIM, f'Unexpected INV-51 catalogue property: {text}')


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def check_tree_statements(ast, source):
    owner, = [node for node in ast['nodes']
              if node['nodeType'] == 'ContractDefinition' and node['name'] == CONTRACT]
    functions = {node['name']: node for node in owner['nodes']
                 if node['nodeType'] == 'FunctionDefinition'}
    source = source.encode()

    def text(node):
        start, length, _ = map(int, node['src'].split(':'))
        fragment = re.sub(r'//[^\n]*', '', source[start:start + length].decode())
        return ' '.join(fragment.strip().rstrip(';').split())

    def statements(name):
        return [text(node) for node in functions[name]['body']['statements']]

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
    require("require(block.timestamp < closesAt(), 'Auction bidding window is closed')" in submission,
            'Missing bidding deadline')
    require("require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted')" in submission,
            'Missing uint96 bid cap')
    block = [
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: msg.sender, settled: false, claimed: false, lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot})',
        'nodes[bidId].height = 1',
        'nodes[bidId].subtreeLots = _amount128(lots)',
        'root = _insert(root, uint96(bidId))',
    ]
    starts = [i for i in range(len(submission)) if submission[i:i + len(block)] == block]
    require(len(starts) == 1, 'Unexpected bid, leaf, or root write')
    require(statements('finalize')[:4] == [
        'address authority = forkAuthority()',
        'uint256 deadline = closesAt()',
        "require(msg.sender == authority, 'Only collateral repair auction fork authority')",
        "require(!finalized && block.timestamp >= deadline, 'Collateral repair auction closing unavailable')",
    ], 'Unexpected finalization guard')
    require(statements('claimBid') == [
        'position = bidPosition(bidId)',
        'if (position.claimed) return position',
        'bids[bidId].claimed = true',
        'uint256 filledLots = position.filledLots',
        'emit BidClaimed(bidId, position.bidder, filledLots)',
        'if (filledLots == 0) return position',
        'uint256 id = root',
        'while (true) { nodes[id].claimedWinningLots += _amount128(filledLots); if (id == bidId) return position; id = _before(bidId, id) ? nodes[id].left : nodes[id].right; }',
    ], 'Unexpected claimBid path update')
    require(statements('bidPosition') == [
        'Bid storage bid = bids[bidId]',
        "if (!finalized) { require(bid.settled, 'Auction has not been finalized'); return BidPosition(bid.bidder, 0, bid.claimed); }",
        'Fill memory fill = previewBid(bidId)',
        'return BidPosition(fill.bidder, fill.filledLots, bid.claimed)',
    ], 'Unexpected bidPosition')
    require(statements('previewBid')[3:6] == [
        'uint256 before = _bidPrefix(bidId)',
        'fill.bidder = bid.bidder',
        'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before)',
    ], 'Unexpected previewBid fill')

    # Storage writer census. Each write target is normalized to its source text.
    found = {}
    for name, function in functions.items():
        for node in walk(function.get('body')):
            target = None
            if node['nodeType'] == 'Assignment':
                target = node['leftHandSide']
            elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            if target is not None:
                found.setdefault(name, set()).add(text(target))
    state = {node['name'] for node in owner['nodes'] if node['nodeType'] == 'VariableDeclaration'}
    # Any storage-pointer local of a function is a write root as well.
    pointers = {name: {node['name'] for node in walk(function.get('body'))
                       if node['nodeType'] == 'VariableDeclaration' and node.get('storageLocation') == 'storage'}
                for name, function in functions.items()}
    writes = {}
    for name, targets in found.items():
        for whole in targets:
            for target in (part.strip() for part in whole.strip('()').split(',')):
                base = re.match(r'[A-Za-z_]\w*', target)
                if base and (base[0] in state or base[0] in pointers[name]):
                    writes.setdefault(name, set()).add(target)
    require(writes == WRITES, f'Unexpected storage writer census: {writes}')
    require(not any(node['nodeType'] == 'InlineAssembly' or
                    (node['nodeType'] == 'MemberAccess' and node['memberName'] == 'delegatecall')
                    for node in walk(owner)), 'Auction has an indirect storage write path')
    # Storage pointers to tree or bid rows are only taken in the audited functions.
    for name, function in functions.items():
        for node in walk(function.get('body')):
            if node['nodeType'] == 'VariableDeclaration' and node.get('storageLocation') == 'storage':
                kind = node['typeDescriptions']['typeString']
                if 'struct SecurityPoolRepairAuction.Node' in kind:
                    require(name in {'_refresh', '_insert', '_nextUnclaimedWinner', '_unclaimedWinningLots',
                                     '_pricePrefix', '_fundedLots', '_bidPrefix', '_lotAt'},
                            f'Unexpected Node pointer in {name}')


def source_check(solc):
    sys.path.insert(0, str(PACKAGE.parent / 'shared'))
    from main_sources import main_compiler_sources
    # The main compiler profile (solidity/ts/compile.ts): OpenOracle's exact 0.8.28 pragma is
    # compiled as 0.8.39, and the vendored OpenZeppelin files are aliased.
    profile = main_compiler_sources(REPO / 'solidity')
    check_claim(pinned(CATALOGUE))
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8' in version, 'Expected native solc 0.8.39+commit.ce47f2c8')
    key = ENTRY.removeprefix('solidity/')
    payload = {
        'language': 'Solidity',
        'sources': {path: {'content': text} for path, text in profile.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}, key: {'': ['ast'], CONTRACT: ['storageLayout']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(payload), text=True
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    closure, pending = set(), [key]
    while pending:
        path = pending.pop()
        if path in closure:
            continue
        closure.add(path)
        pending += [node['absolutePath'] for node in output['sources'][path]['ast']['nodes']
                    if node['nodeType'] == 'ImportDirective']
    for path in closure:
        physical = path if not path.startswith('@openzeppelin/contracts/') else \
            'contracts/statoblast/openOracle/openzeppelin/contracts/' + path.removeprefix('@openzeppelin/contracts/')
        pinned('solidity/' + physical)
    contract_input = {path: {'content': profile[path]} for path in closure}
    ENTRY_KEY = key
    check_tree_statements(output['sources'][ENTRY_KEY]['ast'], contract_input[ENTRY_KEY]['content'])
    check_layout(output['contracts'][ENTRY_KEY][CONTRACT]['storageLayout'])
    print(f'PASS: INV-51 catalogue at {REVISION[:10]}, {len(contract_input)} Solidity inputs, '
          'compiled tree statements, claim path, writer census and layout', flush=True)


def check_layout(layout):
    variables = {field['label']: field for field in layout['storage']}
    types = layout['types']

    def fields(items):
        return {f['label']: (int(f['slot']), f['offset'], types[f['type']]['label']) for f in items}

    def mapping_fields(name):
        return fields(types[types[variables[name]['type']]['value']]['members'])

    expected = {
        'bidCount': (11, 0, 'uint256'),
        'bids': (17, 0, f'mapping(uint256 => struct {CONTRACT}.Bid)'),
        'nodes': (19, 0, f'mapping(uint256 => struct {CONTRACT}.Node)'),
        'root': (20, 0, 'uint96'),
    }
    storage = fields(layout['storage'])
    require(all(storage.get(name) == spec for name, spec in expected.items()),
            f'Unexpected auction storage layout: { {k: storage.get(k) for k in expected} }')
    require(mapping_fields('nodes') == {
        'left': (0, 0, 'uint96'), 'right': (0, 12, 'uint96'), 'height': (0, 24, 'uint8'),
        'subtreeLots': (1, 0, 'uint128'), 'claimedWinningLots': (1, 16, 'uint128'),
    }, 'Unexpected Node layout')
    require(mapping_fields('bids') == {
        'bidder': (0, 0, 'address'), 'settled': (0, 20, 'bool'),
        'claimed': (0, 21, 'bool'), 'lots': (1, 0, 'uint256'),
        'minimumAttoRepPerLot': (2, 0, 'uint256'),
    }, 'Unexpected Bid layout')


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
            subprocess.run([lean, '-DwarningAsError=true', '-o', f'{name}.olean', f'{name}.lean'],
                           cwd=work, env=env, check=True)
        (work / 'Audit.lean').write_text(
            'import Inv51Checked\nimport Inv51Claims\n' +
            ''.join(f'#print axioms Inv51.{name}\n' for name in AUDIT)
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
    source_check(os.environ.get('SOLC_039', 'solc'))
    proof_check(os.environ.get('LEAN', 'lean'))
