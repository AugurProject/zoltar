"""Replay the source-bound public history proof and its focused examples."""

import hashlib
import os
from pathlib import Path
import runpy
import shutil

HERE = Path(__file__).resolve().parent
BASE = runpy.run_path(str(HERE.parent / 'check.py'))
require = BASE['require']
STORAGE = runpy.run_path(str(BASE['INV51'] / 'Storage/check.py'))


def check_history_source(solc):
    source, ast, layout = STORAGE['compile_current'](solc)
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}
    bid_type = types[types[fields['bids']['type']]['value']]
    bid_fields = {field['label']: field for field in bid_type['members']}
    model = (HERE / 'PublicHistory.lean').read_text().splitlines()
    for name, field, kind, width in (
        ('countField', fields['bidCount'], 'uint256', 256),
        ('depositedField', fields['depositedAttoEth'], 'uint256', 256),
        ('withdrawnField', fields['withdrawnCollateral'], 'uint256', 256),
        ('maximumField', fields['maximumBidAttoRepPerLot'], 'uint256', 256),
        ('ownerField', bid_fields['bidder'], 'address', 160),
        ('settledField', bid_fields['settled'], 'bool', 8),
        ('feesRemovedField', bid_fields['feesRemoved'], 'bool', 8),
    ):
        definition = f"def {name} : Field := ⟨{field['slot']}, {8 * field['offset']}, {width}⟩"
        require(types[field['type']]['label'] == kind and definition in model,
                f'PublicHistory layout mismatch: {name}')

    engine, = (node for node in ast['nodes'] if node['nodeType'] == 'ContractDefinition'
               and node['name'] == STORAGE['CONTRACT'])
    functions = {node['name']: node for node in engine['nodes']
                 if node['nodeType'] == 'FunctionDefinition'}
    for caller, callees in (
        ('submitBid', ('_isBidExcluded', '_insert')),
        ('_isBidExcluded', ('_pricePrefix',)),
        ('refundBid', ('earlyRefundAttoEth',)),
        ('earlyRefundAttoEth', ('_bidPrefix',)),
    ):
        calls = {node['expression'].get('referencedDeclaration')
                 for node in BASE['ast_nodes'](functions[caller]['body'])
                 if node.get('nodeType') == 'FunctionCall'}
        require(all(functions[name]['id'] in calls for name in callees),
                f'Unexpected typed calls in {caller}')

    def statements(name):
        for node in functions[name]['body']['statements']:
            start, length, _ = map(int, node['src'].split(':'))
            yield ' '.join(source.encode()[start:start + length].decode().rstrip(';').split())

    require(list(statements('_isBidExcluded')) == [
        'return _pricePrefix(minimum) >= Math.min(targetLots, inventoryAttoRep / minimum)',
    ], 'Unexpected submission exclusion comparison')
    require(list(statements('_pricePrefix')) == [
        'uint256 id = root',
        'while (id != 0) { Node storage node = nodes[id]; uint256 limit = bids[id].minimumAttoRepPerLot; '
        'if (limit <= minimumRepPerLot) { lots += nodes[node.left].subtreeLots + bids[id].lots; '
        'id = node.right; } else id = node.left; }',
    ], 'Unexpected submission prefix traversal')
    for function, ordered in (
        ('submitBid', (
            "require(!_isBidExcluded(minimumAttoRepPerLot), 'Better bids already exclude this bid')",
            'depositedAttoEth += lots * lotAttoEth',
            'bidId = ++bidCount',
            'bids[bidId] = Bid({bidder: bidder, settled: false, feesRemoved: false, '
            'lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot})',
            'root = _insert(root, uint96(bidId))',
        )),
        ('refundBid', (
            'bid.settled = true',
            'emit BidSettled(bidId, bidder, filledLots, amountAttoEth)',
            'emit RefundWithdrawn(bidder, recipient, amountAttoEth)',
            'withdrawnCollateral += amountAttoEth',
            'Collateral.send(collateralToken, recipient, amountAttoEth)',
        )),
    ):
        actual = list(statements(function))
        require(all(statement in actual for statement in ordered)
                and sorted(ordered, key=actual.index) == list(ordered),
                f'Unexpected effect sequence in {function}')

    wrapper = BASE['REPO'] / 'solidity/contracts/statoblast/SecurityPoolRepairAuction.sol'
    require(hashlib.sha256(wrapper.read_bytes()).hexdigest() ==
            '34e7eac07fbc18a156433fa293f71b8730bbb51398a3f978d77e931e3a5b21f1',
            'Canonical controller source changed')
    controller_source = wrapper.read_text()

    def controller_body(signature):
        _, found, following = controller_source.partition(f'\t{signature}')
        body, end, _ = following.partition('\n\t}')
        require(found and end, f'Missing controller body: {signature}')
        return body.splitlines()

    for signature, ordered in (
        ('constructor(', (
            'zoltar = securityPool.zoltar();',
            'universeId = child;',
            'engine = new SecurityPoolUniformPriceRepairAuction(address(this), collateralToken);',
        )),
        ('function open()', (
            'minimumCollateralAttoRepPerLot = floor;',
            'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid);',
            'opened = true;',
        )),
        ('function submitBid(', (
            "require(zoltar.getForkTime(universeId) == 0, 'Collateral repair auction universe forked');",
            "require(minimumAttoRepPerLot >= minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots');",
            'Collateral.pull(collateralToken, msg.sender, address(engine), lots * lotAttoEth);',
            'bidId = engine.submitBid(msg.sender, lots, minimumAttoRepPerLot);',
            'capital.registerRepairAuctionBidder(msg.sender);',
        )),
        ('function refundBid(', (
            'return engine.refundBid(bidId, msg.sender, recipient);',
        )),
    ):
        actual = [line.strip() for line in controller_body(signature)]
        require(all(statement in actual for statement in ordered)
                and sorted(ordered, key=actual.index) == list(ordered),
                f'Unexpected canonical controller binding in {signature}')
    print('PASS: controller links and guards, engine effect sequence and packed fields', flush=True)


def main():
    lean = shutil.which(os.environ.get('LEAN', 'lean'))
    solc = shutil.which(os.environ.get('SOLC', 'solc'))
    require(lean and solc, 'Set LEAN and SOLC or put them on PATH')
    BASE['check_source'](Path(solc).absolute())
    check_history_source(Path(solc).absolute())
    replay = BASE['check_proofs']
    replay.__globals__['MODULES'] += ('PublicHistory/PublicHistory', 'PublicHistory/Examples')
    replay(Path(lean).absolute())


if __name__ == '__main__':
    main()
