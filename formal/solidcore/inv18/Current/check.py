"""Bind INV-18 to the current repair auction and replay its Lean closure.

The clearing engine is part of `SecurityPoolRepairAuction`, a clone whose closing time
and inventory are immutable words of its binding. The historical INV-51 and INV-54
layout modules stay as committed for their replays. This check generates their
current-layout copies by exact substitution after comparing every value with solc.
"""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
INV18 = HERE.parent
FORMAL = INV18.parent
REPO = FORMAL.parents[1]
INV51 = FORMAL / 'inv51'
INV54 = FORMAL / 'inv54'
sys.path.insert(0, str(FORMAL / 'shared'))
from main_sources import IMPORT_PREFIX, OPEN_ORACLE_VENDOR_PREFIX, main_compiler_sources  # noqa: E402

CONTRACT = 'SecurityPoolRepairAuction'
ENTRY = f'contracts/statoblast/{CONTRACT}.sol'
VERSION = '0.8.39+commit.ce47f2c8'
PREREQUISITES = (
    (INV51, (
        'Inv51Height', 'Inv51Rotations', 'Inv51Order', 'Inv51Insert',
        'Inv51Traversal', 'Inv51Stored', 'Inv51History',
        'Storage/Inv51Layout', 'Storage/Inv51Packed', 'Storage/Inv51Refresh',
    )),
    (INV54, ('Inv54Book', 'Inv54Catalogue', 'BidPrefix/Inv54BidPrefix',
             'Lifecycle/Inv54Lifecycle', 'Composition/Inv54Composition')),
)
MODULES = (
    'Prefix/FixedPrefix', 'Prefix/LeftPrune', 'Prefix/MiddleBranch',
    'Prefix/FundedRightStep', 'Prefix/GreatestPrefix', 'Prefix/FundedFloorOrder',
    'Book/RankedBook', 'LotAt/LotAt', 'OrdinalPrices/OrdinalPrices',
    'Book/StorageRows/StorageRows', 'Clearing/Clearing',
    'Clearing/RepresentedClearing', 'Current/PublicView', 'Refund/RefundRead', 'Current/Eligible',
    'Current/PublicHistory', 'Current/Examples',
)
# Statement sequences of the public history entrypoints, in source order.
HISTORY = {
    'submitBid': [
        "require(minimumAttoRepPerLot >= minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots')",
        "require(opened, 'Auction is not accepting bids')",
        "require(block.timestamp < closesAt(), 'Auction bidding window is closed')",
        'uint256 lot = lotAttoEth',
        "require(lots > 0 && lots <= type(uint128).max / lot, 'Auction bid must fund exact whole ETH lots')",
        "require(lots * lot <= type(uint128).max - depositedAttoEth, 'Auction deposits exceed the supported range')",
        "require(minimumAttoRepPerLot > 0 && minimumAttoRepPerLot % repGrid == 0, 'Auction bid must use the REP price grid')",
        "require(minimumAttoRepPerLot <= maximumBidAttoRepPerLot, 'Auction bid exceeds the REP inventory per lot')",
        "require(!_isBidExcluded(minimumAttoRepPerLot), 'Better bids already exclude this bid')",
        "require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted')",
        'depositedAttoEth += lots * lot',
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: msg.sender, settled: false, claimed: false, lots: lots, '
        'minimumAttoRepPerLot: minimumAttoRepPerLot})',
        'nodes[bidId].height = 1',
        'nodes[bidId].subtreeLots = _amount128(lots)',
        'root = _insert(root, uint96(bidId))',
        'bidderIds[msg.sender].push(bidId)',
        'emit BidSubmitted(bidId, msg.sender, lots, minimumAttoRepPerLot)',
        'Collateral.pull(collateralToken, msg.sender, address(this), lots * lot)',
        'capital.registerRepairAuctionBidder(msg.sender)',
    ],
    'refundBid': [
        'Bid storage bid = bids[bidId]',
        "require(bid.bidder == msg.sender, 'Auction bid belongs to another bidder')",
        "require(!bid.settled, 'Auction bid has already been settled')",
        "require(recipient != address(0), 'Auction refund recipient is required')",
        'uint256 filledLots',
        'if (finalized) { Fill memory fill = previewBid(bidId); filledLots = fill.filledLots; '
        'amountAttoEth = fill.refundAttoEth; } else { amountAttoEth = earlyRefundAttoEth(bidId); '
        "require(amountAttoEth != 0, 'Bid may still win'); }",
        "require(amountAttoEth != 0, 'Auction bid has no refund')",
        'bid.settled = true',
        'emit BidSettled(bidId, msg.sender, filledLots, amountAttoEth)',
        'emit RefundWithdrawn(msg.sender, recipient, amountAttoEth)',
        'Collateral.send(collateralToken, recipient, amountAttoEth)',
    ],
    'earlyRefundAttoEth': [
        'Bid storage bid = bids[bidId]',
        'if (finalized || bid.bidder == address(0) || bid.settled) return 0',
        'uint256 capacity = Math.min(targetLots, inventoryAttoRep() / bid.minimumAttoRepPerLot)',
        'if (_bidPrefix(bidId) < capacity) return 0',
        'return bid.lots * lotAttoEth',
    ],
    'claimBid': [
        'position = bidPosition(bidId)',
        'if (position.claimed) return position',
        'bids[bidId].claimed = true',
        'uint256 filledLots = position.filledLots',
        'emit BidClaimed(bidId, position.bidder, filledLots)',
        'if (filledLots == 0) return position',
        'uint256 id = root',
        'while (true) { nodes[id].claimedWinningLots += _amount128(filledLots); if (id == bidId) return position; '
        'id = _before(bidId, id) ? nodes[id].left : nodes[id].right; }',
    ],
    '_isBidExcluded': ['return _pricePrefix(minimum) >= Math.min(targetLots, inventoryAttoRep() / minimum)'],
    '_pricePrefix': [
        'uint256 id = root',
        'while (id != 0) { Node storage node = nodes[id]; uint256 limit = bids[id].minimumAttoRepPerLot; '
        'if (limit <= minimumRepPerLot) { lots += nodes[node.left].subtreeLots + bids[id].lots; '
        'id = node.right; } else id = node.left; }',
    ],
}
STANDARD_AXIOMS = {'propext', 'Classical.choice', 'Quot.sound'}
AUDIT = re.compile(
    r"^'([^']+)' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
    re.MULTILINE,
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def nodes_of(value):
    if isinstance(value, dict):
        yield value
        for child in value.values():
            yield from nodes_of(child)
    elif isinstance(value, list):
        for child in value:
            yield from nodes_of(child)


def compile_current(solc):
    require(VERSION in subprocess.check_output([solc, '--version'], text=True), f'Expected solc {VERSION}')
    sources = main_compiler_sources(REPO / 'solidity')
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': text} for name, text in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}, ENTRY: {CONTRACT: ['storageLayout']}}},
    }
    output = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    closure, pending = set(), [ENTRY]
    while pending:
        name = pending.pop()
        if name not in closure:
            closure.add(name)
            pending += [node['absolutePath'] for node in output['sources'][name]['ast']['nodes']
                        if node['nodeType'] == 'ImportDirective']
    return sources, closure, output


def on_disk(name):
    """The repository file behind a compiler source key, including OpenOracle's import aliases."""
    if name.startswith(IMPORT_PREFIX):
        name = OPEN_ORACLE_VENDOR_PREFIX + name[len(IMPORT_PREFIX):]
    return 'solidity/' + name


def check_pins(sources, closure):
    pins = dict(reversed(line.split('  ', 1)) for line in (HERE / 'sources.sha256').read_text().splitlines())
    catalogue = pins.pop('docs/reference/invariants.html#inv-18')
    entry = re.search(r'<details[^>]*id="inv-18".*?</details>', (REPO / 'docs/reference/invariants.html').read_text(), re.S)
    require(entry and hashlib.sha256(entry[0].encode()).hexdigest() == catalogue, 'INV-18 catalogue entry changed')
    require(set(pins) == {on_disk(name) for name in closure}, 'Solidity pins differ from the auction import closure')
    for path, digest in pins.items():
        require(hashlib.sha256((REPO / path).read_bytes()).hexdigest() == digest, f'Source pin mismatch: {path}')


def check_declarations(output):
    unit = output['sources'][ENTRY]['ast']
    source = (REPO / 'solidity' / ENTRY).read_bytes()
    owner, = (node for node in unit['nodes'] if node['nodeType'] == 'ContractDefinition' and node['name'] == CONTRACT)
    functions = {node['name']: node for node in owner['nodes'] if node['nodeType'] == 'FunctionDefinition'}
    variables = {node['name']: node for node in owner['nodes'] if node['nodeType'] == 'VariableDeclaration'}
    clearing = f'struct {CONTRACT}.Clearing'
    for name, visibility, arguments, result in (
        ('previewFinalization', 'external', ('uint256', 'uint256'), clearing),
        ('_clear', 'private', ('uint256', 'uint256'), clearing),
        ('_fundedLots', 'private', ('uint256', 'uint256'), 'uint256'),
        ('_lotAt', 'private', ('uint256',), 'uint256'),
        ('_before', 'private', ('uint256', 'uint256'), 'bool'),
        ('closesAt', 'public', (), 'uint256'),
        ('inventoryAttoRep', 'public', (), 'uint256'),
    ):
        function = functions[name]
        inputs = tuple(p['typeDescriptions']['typeString'] for p in function['parameters']['parameters'])
        outputs = tuple(p['typeDescriptions']['typeString'] for p in function['returnParameters']['parameters'])
        require(function['body'] and function['visibility'] == visibility and function['stateMutability'] == 'view'
                and not function['modifiers'] and inputs == arguments and outputs == (result,),
                f'Unexpected typed declaration: {name}')

    def statements(name):
        def text(node):
            start, length, _ = map(int, node['src'].split(':'))
            return ' '.join(source[start:start + length].decode().strip().rstrip(';').split())
        return [text(node) for node in functions[name]['body']['statements']]

    # The modeled bodies, statement by statement.
    expected = {
        'previewFinalization': ['if (finalized) return clearing', 'return _clear(maximumFilledLots, floorAttoRepPerLot)'],
        '_clear': [
            "require(opened, 'Auction has not started')",
            "require(maximumFilledLots <= targetLots, 'Auction raise limit exceeds its target')",
            "require(floorAttoRepPerLot % repGrid == 0, 'Auction floor must use the REP price grid')",
            'if (maximumFilledLots == 0) return result',
            'result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot)',
            'if (result.filledLots == 0) return result',
            'uint256 marginal = bids[_lotAt(result.filledLots)].minimumAttoRepPerLot',
            'result.raiseLimitReached = result.filledLots == maximumFilledLots',
            'result.attoRepPerLot = Math.max(marginal, floorAttoRepPerLot)',
            'result.raisedAttoEth = result.filledLots * lotAttoEth',
            'result.soldAttoRep = result.filledLots * result.attoRepPerLot',
        ],
        '_fundedLots': [
            'uint256 inventory = inventoryAttoRep()',
            'uint256 id = root',
            'while (id != 0) { Node storage node = nodes[id]; uint256 before = lots + nodes[node.left].subtreeLots; '
            'uint256 capacity = Math.min(maximumFilledLots, inventory / Math.max(bids[id].minimumAttoRepPerLot, floorAttoRepPerLot)); '
            'if (capacity < before) id = node.left; else if (capacity <= before + bids[id].lots) return capacity; '
            'else { lots = before + bids[id].lots; id = node.right; } }',
        ],
        'closesAt': ['return SecurityPoolBoundClones.word(3, BINDING_WORDS)'],
        'inventoryAttoRep': ['return SecurityPoolBoundClones.word(4, BINDING_WORDS)'],
        '_refresh': [
            'Node storage node = nodes[id]',
            'uint8 leftHeight = nodes[node.left].height',
            'uint8 rightHeight = nodes[node.right].height',
            'node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 1',
            'node.subtreeLots = _amount128(uint256(nodes[node.left].subtreeLots) + bids[id].lots + nodes[node.right].subtreeLots)',
        ],
        '_amount128': ["require(value <= type(uint128).max, 'Auction amount exceeds the supported range')", 'return uint128(value)'],
    }
    for name, outer, inner in (('_rotateLeft', 'right', 'left'), ('_rotateRight', 'left', 'right')):
        expected[name] = [f'pivot = nodes[id].{outer}', f'nodes[id].{outer} = nodes[pivot].{inner}',
                          f'nodes[pivot].{inner} = id', '_refresh(id)', '_refresh(pivot)']
    expected.update(HISTORY)
    for name, body in expected.items():
        require(statements(name) == body, f'Unexpected typed-AST body for {name}')
    # Before closing, bidPosition admits only a settled bid and reports no fill.
    position = statements('bidPosition')
    require(position[1].startswith('if (!finalized) {') and position[1].endswith(
        "require(bid.settled, 'Auction has not been finalized'); return BidPosition(bid.bidder, 0, bid.claimed); }"),
        'Unexpected open-auction bid position')
    for name, modifiers in (('submitBid', ['nonReentrant']), ('refundBid', ['nonReentrant']), ('claimBid', ['onlyCapital'])):
        require([m['modifierName']['name'] for m in functions[name]['modifiers']] == modifiers
                and functions[name]['visibility'] == 'external', f'Unexpected entrypoint {name}')
    # Each call above resolves to the declaration in this contract.
    for caller, callee in (('previewFinalization', '_clear'), ('_clear', '_fundedLots'), ('_clear', '_lotAt'),
                           ('_fundedLots', 'inventoryAttoRep'), ('submitBid', '_isBidExcluded'),
                           ('submitBid', 'closesAt'), ('submitBid', '_insert'), ('_isBidExcluded', '_pricePrefix'),
                           ('_isBidExcluded', 'inventoryAttoRep'), ('refundBid', 'earlyRefundAttoEth'),
                           ('earlyRefundAttoEth', '_bidPrefix'), ('earlyRefundAttoEth', 'inventoryAttoRep'),
                           ('claimBid', 'bidPosition')):
        require(functions[callee]['id'] in {node['expression'].get('referencedDeclaration')
                                            for node in nodes_of(functions[caller]['body'])
                                            if node.get('nodeType') == 'FunctionCall'},
                f'{caller} does not resolve its call to {callee}')
    words = variables['BINDING_WORDS']
    require(words['constant'] and words['value'].get('value') == '6', 'Unexpected clone binding width')
    for name in ('opened', 'finalized'):
        require(variables[name]['visibility'] == 'public' and not variables[name]['constant'], f'Unexpected {name}')


def generated_layouts(layout):
    """Compare the compiler layout with the current values and return the generated module copies."""
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}

    def shape(field):
        return int(field['slot']), field['offset'] * 8, int(types[field['type']]['numberOfBytes']) * 8, types[field['type']]['label']

    def members(name):
        kind = types[fields[name]['type']]
        require(kind['encoding'] == 'mapping' and types[kind['key']]['label'] == 'uint256'
                and fields[name]['offset'] == 0, f'Unexpected mapping declaration for {name}')
        value = types[kind['value']]
        return int(fields[name]['slot']), value['numberOfBytes'], {m['label']: m for m in value['members']}

    bids_slot, bid_bytes, bids = members('bids')
    nodes_slot, node_bytes, nodes = members('nodes')
    require(node_bytes == '64' and set(nodes) == {'left', 'right', 'height', 'subtreeLots', 'claimedWinningLots'},
            'Unexpected Node members or extent')
    node_shapes = {name: shape(field) for name, field in nodes.items()}
    require(node_shapes == {'left': (0, 0, 96, 'uint96'), 'right': (0, 96, 96, 'uint96'),
                            'height': (0, 192, 8, 'uint8'), 'subtreeLots': (1, 0, 128, 'uint128'),
                            'claimedWinningLots': (1, 128, 128, 'uint128')}, f'Unexpected Node layout {node_shapes}')
    require(shape(bids['lots'])[:3] == (1, 0, 256) and shape(bids['minimumAttoRepPerLot'])[:3] == (2, 0, 256),
            'Unexpected Bid layout')
    root = shape(fields['root'])
    require(root[1:] == (0, 96, 'uint96'), 'Unexpected root layout')
    substitutions = {
        INV51 / 'Storage/Inv51Layout.lean': [
            ('def bidsSlot : Nat := 15\n', f'def bidsSlot : Nat := {bids_slot}\n'),
            ('def nodesSlot : Nat := 17\n', f'def nodesSlot : Nat := {nodes_slot}\n'),
            # The current row's second 128-bit lane is claimedWinningLots: zero while bidding,
            # incremented along a winner's path only after finalization, as removedLots was.
            ('def nodeRemovedLots : Field := ⟨1, 128, 128⟩\n',
             '-- Current Node.claimedWinningLots (generated from the compiler layout).\n'
             'def nodeRemovedLots : Field := ⟨1, 128, 128⟩\n'),
            ('def nodePendingAttoEth : Field := ⟨2, 0, 128⟩\n', ''),
            ('def nodeOwnedAttoEth : Field := ⟨2, 128, 128⟩\n', ''),
        ],
        INV54 / 'BidPrefix/Inv54BidPrefix.lean': [
            ('def rootField : Field := ⟨18, 0, 96⟩\n', f'def rootField : Field := ⟨{root[0]}, 0, 96⟩\n'),
        ],
    }
    generated = {}
    for path, edits in substitutions.items():
        text = path.read_text()
        for old, new in edits:
            require(text.count(old) == 1, f'Expected one {old.strip()} in {path.name}')
            text = text.replace(old, new)
        generated[path] = text
    require('def bidMinimumField : Field := ⟨2, 0, 256⟩' in generated[INV54 / 'BidPrefix/Inv54BidPrefix.lean']
            and 'def bidLots : Field := ⟨1, 0, 256⟩' in generated[INV51 / 'Storage/Inv51Layout.lean']
            and all(f'def node{name[0].upper() + name[1:]} : Field := ⟨{s}, {o}, {w}⟩' in generated[INV51 / 'Storage/Inv51Layout.lean']
                    for name, (s, o, w, _) in node_shapes.items() if name != 'claimedWinningLots'),
            'Generated layout differs from the compiler layout')

    # PublicHistory scalar and bid-row fields.
    history = (HERE / 'PublicHistory.lean').read_text().splitlines()
    bid_fields = {m['label']: m for m in types[types[fields['bids']['type']]['value']]['members']}
    for name, field, kind in (
        ('countField', fields['bidCount'], 'uint256'), ('depositedField', fields['depositedAttoEth'], 'uint256'),
        ('maximumField', fields['maximumBidAttoRepPerLot'], 'uint256'),
        ('floorField', fields['minimumCollateralAttoRepPerLot'], 'uint256'),
        ('ownerField', bid_fields['bidder'], 'address'), ('settledField', bid_fields['settled'], 'bool'),
        ('claimedField', bid_fields['claimed'], 'bool'),
    ):
        slot, offset, width, label = shape(field)
        require(label == kind and f'def {name} : Field := ⟨{slot}, {offset}, {width}⟩' in history,
                f'PublicHistory layout mismatch: {name}')

    # PublicView scalar and clearing reads.
    view = (HERE / 'PublicView.lean').read_text()
    for name, kind in (('lotAttoEth', 'uint256'), ('targetLots', 'uint256'), ('repGrid', 'uint256')):
        slot, offset, _, label = shape(fields[name])
        require(label == kind and offset == 0 and f'  {name} := slot memory {slot}\n' in view,
                f'PublicView layout mismatch for {name}')
    for name in ('opened', 'finalized'):
        slot, offset, width, label = shape(fields[name])
        require(label == 'bool' and width == 8 and f'  {name} := boolSlot memory {slot} {offset}\n' in view,
                f'PublicView layout mismatch for {name}')
    base, offset, _, _ = shape(fields['clearing'])
    expected = [('attoRepPerLot', 0, 0, 256, 'uint256'), ('filledLots', 1, 0, 256, 'uint256'),
                ('raisedAttoEth', 2, 0, 256, 'uint256'), ('soldAttoRep', 3, 0, 256, 'uint256'),
                ('raiseLimitReached', 4, 0, 8, 'bool')]
    require(offset == 0 and [(m['label'], *shape(m)) for m in types[fields['clearing']['type']]['members']] == expected,
            'Clearing member layout mismatch')
    reads = [f'(slot memory {base + index}).toNat' for index in range(4)] + [f'boolSlot memory {base + 4}']
    require('clearing := ⟨' + ', '.join(reads) + '⟩' in ' '.join(view.split()),
            'PublicView Clearing reads differ from the compiler layout')
    return generated


def check_proofs(lean, generated):
    version = subprocess.check_output([lean, '--version'], text=True).strip()
    require(version.startswith('Lean (version 4.36.0,'), f'Expected Lean 4.36.0, got {version}')
    count = 0
    with tempfile.TemporaryDirectory(prefix='inv18-current-') as directory:
        build = Path(directory)
        env = dict(os.environ, LEAN_PATH=str(build))
        for root, modules in (*PREREQUISITES, (INV18, MODULES)):
            for module in modules:
                source = root / f'{module}.lean'
                staged = build / source.name
                if source in generated:
                    staged.write_text(generated[source])
                else:
                    shutil.copyfile(source, staged)
                print(f'Checking {source.relative_to(FORMAL)}{" (current layout)" if source in generated else ""}', flush=True)
                output = subprocess.run(
                    [lean, '-DwarningAsError=true', '-Dpp.fullNames=true', '-o', staged.with_suffix('.olean').name, staged.name],
                    cwd=build, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                )
                print(output.stdout, end='', flush=True)
                require(output.returncode == 0, f'Lean rejected {source.name}')
                reports = dict(AUDIT.findall(output.stdout))
                if root == INV18:
                    roots = set(re.findall(r'^#print axioms (\S+)$', staged.read_text(), re.MULTILINE))
                    require(roots and roots <= reports.keys(), f'Missing axiom audits in {source.name}')
                for theorem, report in reports.items():
                    axioms = set(re.split(r',\s*', report.strip())) - {''}
                    require(axioms <= STANDARD_AXIOMS, f'Unexpected axioms for {theorem}: {axioms}')
                count += len(reports)
    print(f'PASS: {len(MODULES)} INV-18 modules on the current layout and {count} axiom audits')


if __name__ == '__main__':
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC_039', 'solc-0.8.39'))
    require(lean, 'Set LEAN to Lean 4.36.0 or put it on PATH')
    require(solc, f'Set SOLC_039 to native solc {VERSION}')
    sources, closure, output = compile_current(Path(solc).absolute())
    check_pins(sources, closure)
    check_declarations(output)
    generated = generated_layouts(output['contracts'][ENTRY][CONTRACT]['storageLayout'])
    print('PASS: current import closure and catalogue entry, typed bodies, clone words and storage layout', flush=True)
    check_proofs(Path(lean).absolute(), generated)
