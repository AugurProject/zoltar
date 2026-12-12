"""Bind the ordinary submit route and replay the admission-to-quote proof."""

import json
import os
from pathlib import Path
import runpy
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

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
BASELINE = '2ab8fc01d4e8b692bebe31b62ca5f281ea5a984c'
CORE = 'formal/solidcore'
INV54 = f'{CORE}/inv54'
OPENING = f'{INV54}/OpeningWrites'
WRAPPER = f'{INV54}/QuoteWrapper'
INSERTION = (
    'Storage/Inv51RotationWrites', 'Storage/Inv51StoredBridge', 'Frame/Inv51Frame',
    'Insertion/Inv51InsertionTree', 'Insertion/Inv51InsertionRun',
    'Insertion/Inv51InsertionSubmit', 'Insertion/Inv51InsertionHistory',
    'Refresh/Inv51RefreshTrace', 'Committed/Inv51Preimages', 'Committed/Inv51Committed',
)


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT)


def pinned(path):
    return PR3.build_bytes(path, git('show', f'{BASELINE}:{path}'), ROOT).decode()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def bind_admission(opening):
    sources = opening['source_closure']()
    for path, value in sources.items():
        require(pinned(path) == value['content'] == (ROOT / path).read_text(),
                f'Admission source closure drift: {path}')
    catalogue = 'docs/reference/invariants.html'
    literal = pinned(catalogue)
    property_text = (
        'For an existing unsettled bid in an open auction, immediate early-refund eligibility is '
        'equivalent to receiving zero lots if bidding stopped now and the engine closed at its '
        'original maximum raise with floor zero. Once this most favorable close cannot include '
        'the bid, extensions of bidding, a higher floor, or a smaller raise limit cannot restore it.'
    )
    section = literal.split('id="inv-54">', 1)[-1].split('</details>', 1)[0]
    require(f'<div class="invariant-property">{property_text}</div>' in section,
            'Literal INV-54 catalogue drift')
    controller_path, engine_path = (opening[name] for name in ('CONTROLLER_PATH', 'ENGINE_PATH'))
    request = {'language': 'Solidity', 'sources': sources, 'settings': {'outputSelection': {
        '*': {'': ['ast'], '*': ['abi', 'evm.methodIdentifiers', 'storageLayout']},
    }}}
    result = json.loads(subprocess.check_output(
        [os.environ.get('SOLC', 'solc'), '--standard-json', '--no-import-callback'],
        input=json.dumps(request), text=True, timeout=120))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    def route(path, name, signature, modifier, expected):
        contract = opening['members'](result, path, name)
        fn = contract['submitBid']
        compiled = result['contracts'][path][name]
        require(signature in compiled['evm']['methodIdentifiers'] and fn['visibility'] == 'external'
                and [m['modifierName']['name'] for m in fn['modifiers']] == [modifier],
                f'Submit dispatch or modifier drift: {name}')
        output = fn['returnParameters']['parameters']
        require([(p['name'], p['typeDescriptions']['typeString']) for p in output] ==
                [('bidId', 'uint256')], f'Return lane drift: {name}')
        statements = fn['body']['statements']
        require([opening['source_text'](sources[path]['content'], stmt) for stmt in statements] ==
                expected, f'Ordered submit path drift: {name}')
        return contract, compiled

    controller, _ = route(controller_path, opening['CONTROLLER'], 'submitBid(uint256,uint256)',
                          'nonReentrant', [
        "require(zoltar.getForkTime(universeId) == 0, 'Collateral repair auction universe forked')",
        "require(minimumAttoRepPerLot >= minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots')",
        'Collateral.pull(collateralToken, msg.sender, address(engine), lots * lotAttoEth)',
        'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot)',
        'capital.registerRepairAuctionBidder(msg.sender)',
    ])
    engine, compiled = route(engine_path, opening['ENGINE'], 'submitBid(address,uint256,uint256)',
                             'onlyController', [
        "require(initialized(), 'Auction is not accepting bids')",
        "require(block.timestamp < closesAt, 'Auction bidding window is closed')",
        "require(lots > 0 && lots <= type(uint128).max / lotAttoEth, 'Auction bid must fund exact whole ETH lots')",
        "require(lots * lotAttoEth <= type(uint128).max - depositedAttoEth, 'Auction deposits exceed the supported range')",
        "require(minimumAttoRepPerLot > 0 && minimumAttoRepPerLot % repGrid == 0, 'Auction bid must use the REP price grid')",
        "require(minimumAttoRepPerLot <= maximumBidAttoRepPerLot, 'Auction bid exceeds the REP inventory per lot')",
        "require(!_isBidExcluded(minimumAttoRepPerLot), 'Better bids already exclude this bid')",
        "require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted')",
        "require(collateralToken.balanceOf(address(this)) + withdrawnCollateral >= depositedAttoEth + lots * lotAttoEth, 'Auction bid collateral missing')",
        'depositedAttoEth += lots * lotAttoEth',
        'bidId = ++bidCount',
        'bids[bidId] = Bid({bidder: bidder, settled: false, feesRemoved: false, lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot})',
        'nodes[bidId].height = 1',
        'nodes[bidId].subtreeLots = _amount128(lots)',
        'root = _insert(root, uint96(bidId))',
        'bidderIds[bidder].push(bidId)',
        'emit BidSubmitted(bidId, bidder, lots, minimumAttoRepPerLot)',
    ])
    call = controller['submitBid']['body']['statements'][3]['expression']['rightHandSide']['expression']
    require(call['referencedDeclaration'] == engine['submitBid']['id'] and
            call['expression']['referencedDeclaration'] == controller['engine']['id'],
            'Controller engine dispatch target drift')
    helpers = {
        'initialized': '{ return closesAt != 0; }',
        '_isBidExcluded': '{ return _pricePrefix(minimum) >= Math.min(targetLots, inventoryAttoRep / minimum); }',
        '_pricePrefix': (
            '{ uint256 id = root; while (id != 0) { Node storage node = nodes[id]; '
            'uint256 limit = bids[id].minimumAttoRepPerLot; if (limit <= minimumRepPerLot) { '
            'lots += nodes[node.left].subtreeLots + bids[id].lots; id = node.right; } '
            'else id = node.left; } }'
        ),
        '_before': (
            '{ uint256 first = bids[a].minimumAttoRepPerLot; uint256 second = bids[b].minimumAttoRepPerLot; '
            'return first < second || (first == second && a < b); }'
        ),
        '_insert': (
            '{ if (id == 0) return added; Node storage node = nodes[id]; '
            'if (_before(added, id)) node.left = _insert(node.left, added); '
            'else node.right = _insert(node.right, added); _refresh(id); '
            'if (nodes[node.left].height > nodes[node.right].height + 1) { '
            'if (!_before(added, node.left)) node.left = _rotateLeft(node.left); '
            'return _rotateRight(id); } '
            'if (nodes[node.right].height > nodes[node.left].height + 1) { '
            'if (_before(added, node.right)) node.right = _rotateRight(node.right); '
            'return _rotateLeft(id); } return id; }'
        ),
    }
    for name, body in helpers.items():
        require(opening['source_text'](sources[engine_path]['content'], engine[name]['body']) == body,
                f'Admission helper drift: {name}')
    layout = compiled['storageLayout']
    checker = runpy.run_path(str(ROOT / CORE / 'inv51/Storage/check.py'))
    checker['check_layout'](layout)
    checker['check_bodies'](sources[engine_path]['content'], result['sources'][engine_path]['ast'])
    fields = {e['label']: (e['slot'], e['offset'], layout['types'][e['type']]['label'])
              for e in layout['storage']}
    for field, lane in {
        'depositedAttoEth': ('6', 0, 'uint256'), 'withdrawnCollateral': ('7', 0, 'uint256'),
        'bidCount': ('8', 0, 'uint256'), 'bidderIds': ('16', 0, 'mapping(address => uint256[])'),
        'root': ('18', 0, 'uint96'),
    }.items():
        require(fields[field] == lane, f'Submit storage drift: {field}')
    bid = next(entry for entry in layout['storage'] if entry['label'] == 'bids')
    mapping = layout['types'][bid['type']]
    lanes = [(e['label'], e['slot'], e['offset'], layout['types'][e['type']]['numberOfBytes'])
             for e in layout['types'][mapping['value']]['members']]
    require(lanes == [
        ('bidder', '0', 0, '20'), ('settled', '0', 20, '1'), ('feesRemoved', '0', 21, '1'),
        ('lots', '1', 0, '32'), ('minimumAttoRepPerLot', '2', 0, '32'),
    ], 'Bid store lanes drift')
    print('PASS: pinned ordinary controller route, engine submit order, insertion and packed storage', flush=True)


def main():
    with tempfile.TemporaryDirectory(prefix='inv54-admission-') as tmp:
        stage = Path(tmp)
        opening_driver = stage / 'opening.py'
        opening_driver.write_text(pinned(f'{OPENING}/replay.py').replace(
            'ROOT = HERE.parents[3]', f'ROOT = Path({str(ROOT)!r})', 1))
        opening = runpy.run_path(str(opening_driver))
        layout = opening['bind_opening']()
        checker = f'{CORE}/inv51/Storage/check.py'
        require((ROOT / checker).read_text() == pinned(checker), 'INV-51 source checker drift')
        bind_admission(opening)
        for path in git('ls-tree', '-r', '--name-only', BASELINE, WRAPPER).decode().splitlines():
            (stage / Path(path).name).write_text(pinned(path))
        (stage / 'OpeningLayout.lean').write_text(layout)
        (stage / 'OpeningWrites.lean').write_text(pinned(f'{OPENING}/OpeningWrites.lean'))
        for path in INSERTION:
            (stage / (Path(path).name + '.lean')).write_text(pinned(f'{CORE}/inv51/{path}.lean'))
        for name in ('AdmissionWrites', 'AdmissionExample'):
            (stage / f'{name}.lean').write_bytes((HERE / f'{name}.lean').read_bytes())
        driver = stage / 'replay.py'
        script = (ROOT / WRAPPER / 'replay.py').read_text()
        anchor = "'QuoteWrapperReached', 'QuoteWrapperPublic', 'QuoteWrapperCut'):"
        require(script.count(anchor) == 1, 'Published replay module list drift')
        extra = ('OpeningLayout', 'OpeningWrites',
                 *(Path(path).name for path in INSERTION), 'AdmissionWrites', 'AdmissionExample')
        script = script.replace(anchor, anchor[:-2] + ', ' + ', '.join(map(repr, extra)) + '):')
        script = script.replace('ROOT = HERE.parents[3]', f'ROOT = Path({str(ROOT)!r})')
        anchor = 'EXACT_AXIOMS = {'
        require(script.count(anchor) == 1, 'Published replay audit drift')
        script = script.replace(anchor, anchor + """
    'Inv54.OpeningWrites.Represented.frame': WORD_AXIOMS,
    'Inv54.OpeningWrites.Represented.genesis': BASE_AXIOMS,
    'Inv54.OpeningWrites.Represented.opening': BASE_AXIOMS,
    'Inv54.OpeningWrites.abi_return_from_open': NATIVE_AXIOMS,
    'Inv54.AdmissionWrites.opening_rep': BASE_AXIOMS,
    'Inv54.AdmissionWrites.Route.refines': BASE_AXIOMS,
    'Inv54.AdmissionWrites.Route.extend': BASE_AXIOMS,
    'Inv54.AdmissionWrites.abi_return_after_admission': NATIVE_AXIOMS,
    'Inv54.AdmissionWrites.abi_return_at_later_cut': NATIVE_AXIOMS,
    'Inv54.AdmissionWrites.Example.first_bid': BASE_AXIOMS,""")
        owners = 'NATIVE_OWNERS = {'
        require(script.count(owners) == 1, 'Published replay certificate owners drift')
        script = script.replace(owners, owners + """
    'Inv54.OpeningWrites.abi_return_from_open': WRAPPER | MIN,
    'Inv54.AdmissionWrites.abi_return_after_admission': WRAPPER | MIN,
    'Inv54.AdmissionWrites.abi_return_at_later_cut': WRAPPER | MIN,""")
        driver.write_text(script)
        subprocess.run(['python3', '-IB', str(driver)], cwd=ROOT, check=True)


if __name__ == '__main__':
    main()
