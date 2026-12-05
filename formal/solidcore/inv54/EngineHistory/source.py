"""Check the compiler binding of the open writer census and refund projection."""

import json
import os
import subprocess


def check(opening):
    sources = opening['source_closure']()
    engine_path, controller_path = (opening[name] for name in ('ENGINE_PATH', 'CONTROLLER_PATH'))
    solc = os.environ.get('SOLC', 'solc')
    version = subprocess.check_output([solc, '--version'], text=True)
    require = opening['require']
    require('Version: 0.8.35+commit.47b9dedd' in version, 'Expected native solc 0.8.35')
    request = {'language': 'Solidity', 'sources': sources, 'settings': {'outputSelection': {
        '*': {'': ['ast'], '*': ['abi', 'evm.methodIdentifiers', 'storageLayout']},
    }}}
    result = json.loads(subprocess.check_output(
        [solc, '--standard-json', '--no-import-callback'], input=json.dumps(request), text=True))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    engine = opening['members'](result, engine_path, opening['ENGINE'])
    controller = opening['members'](result, controller_path, opening['CONTROLLER'])

    def body(path, declaration):
        return opening['source_text'](sources[path]['content'], declaration['body'])

    writers = {'startRepairAuction', 'submitBid', 'finalizeUnopened', 'finalize', 'refundBid',
               'allocateAndRemoveFees'}
    public_writes = {name for name, fn in engine.items()
                     if fn['nodeType'] == 'FunctionDefinition' and fn['kind'] == 'function'
                     and fn['visibility'] in ('external', 'public')
                     and fn['stateMutability'] not in ('view', 'pure')}
    require(public_writes == writers, 'Engine writer census drift')
    for name in writers:
        require([m['modifierName']['name'] for m in engine[name]['modifiers']] == ['onlyController'],
                f'Engine writer authorization drift: {name}')

    def nodes(obj):
        if isinstance(obj, dict):
            yield obj
            for value in obj.values():
                yield from nodes(value)
        elif isinstance(obj, list):
            for value in obj:
                yield from nodes(value)

    writer_ids = {engine[name]['id']: name for name in writers}
    edges = {}
    for name, fn in controller.items():
        called = [writer_ids[node['referencedDeclaration']] for node in nodes(fn)
                  if node.get('nodeType') == 'MemberAccess'
                  and node.get('referencedDeclaration') in writer_ids
                  and node.get('expression', {}).get('referencedDeclaration') == controller['engine']['id']]
        if called:
            edges[name] = called
    require(edges == {'open': ['startRepairAuction'], 'submitBid': ['submitBid'],
                      'finalize': ['finalizeUnopened', 'finalize'],
                      'claimAndRemoveFees': ['allocateAndRemoveFees'], 'refundBid': ['refundBid']},
            f'Controller engine route census drift: {edges}')
    finalize = body(controller_path, controller['finalize'])
    require('uint256 floorAttoRepPerLot; if (eligible) (, floorAttoRepPerLot) = _lotFloor(feed.conservativePrice());'
            in finalize and 'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);' in finalize,
            'Controller sale and cancellation operands drift')
    require(body(controller_path, controller['refundBid']) ==
            '{ return engine.refundBid(bidId, msg.sender, recipient); }', 'Refund route drift')
    require([m['modifierName']['name'] for m in controller['refundBid']['modifiers']] == ['nonReentrant'],
            'Controller refund lock drift')
    require(body(engine_path, engine['refundBid']) == (
        "{ Bid storage bid = bids[bidId]; require(bid.bidder == bidder, 'Auction bid belongs to another bidder'); "
        "require(!bid.settled, 'Auction bid has already been settled'); "
        "require(recipient != address(0), 'Auction refund recipient is required'); uint256 filledLots; "
        "if (finalized) { Fill memory fill = previewBid(bidId); filledLots = fill.filledLots; "
        "amountAttoEth = fill.refundAttoEth; } else { amountAttoEth = earlyRefundAttoEth(bidId); "
        "require(amountAttoEth != 0, 'Bid may still win'); } "
        "require(amountAttoEth != 0, 'Auction bid has no refund'); bid.settled = true; "
        "emit BidSettled(bidId, bidder, filledLots, amountAttoEth); "
        "emit RefundWithdrawn(bidder, recipient, amountAttoEth); withdrawnCollateral += amountAttoEth; "
        "Collateral.send(collateralToken, recipient, amountAttoEth); }"), 'Refund body drift')
    collateral_path = 'solidity/contracts/Collateral.sol'
    collateral = opening['members'](result, collateral_path, 'Collateral')
    safe_path = 'solidity/contracts/SafeERC20Ops.sol'
    safe = opening['members'](result, safe_path, 'SafeERC20Ops')

    def referenced(caller, callee):
        return sum(node.get('nodeType') == 'MemberAccess'
                   and node.get('referencedDeclaration') == callee['id'] for node in nodes(caller['body']))

    require(referenced(engine['refundBid'], collateral['send']) == 1, 'Refund send target drift')
    require(body(collateral_path, collateral['send']) == (
        '{ if (amount == 0) return; uint256 beforeBalance = token.balanceOf(to); '
        'uint256 beforeSender = token.balanceOf(address(this)); token.safeTransfer(to, amount); '
        'require(token.balanceOf(to) == beforeBalance + amount && '
        "token.balanceOf(address(this)) + amount == beforeSender, 'Collateral transfer amount mismatch'); }"
    ), 'Collateral send order, checked arithmetic or balance guard drift')
    require(referenced(collateral['send'], safe['safeTransfer']) == 1, 'Collateral safeTransfer target drift')
    require(body(safe_path, safe['safeTransfer']) ==
            '{ _callOptionalReturn(token, abi.encodeCall(IERC20.transfer, (receiver, amount))); }',
            'Safe transfer operands drift')
    require(body(safe_path, safe['_callOptionalReturn']) == (
        "{ require(address(token).code.length > 0, 'SafeERC20Ops token address must contain contract code'); "
        "(bool success, bytes memory returnData) = address(token).call(callData); "
        "require(success, 'SafeERC20Ops token call reverted'); if (returnData.length > 0) { "
        "require(abi.decode(returnData, (bool)), 'SafeERC20Ops token returned false from ERC20 call'); } }"
    ), 'Safe transfer success guards drift')
    preview = body(engine_path, engine['previewFinalization'])
    require(preview.startswith(
        "{ if (finalized) return clearing; require(initialized(), 'Auction has not started'); "
        "require(maximumFilledLots <= targetLots, 'Auction raise limit exceeds its target'); "
        "require(floorAttoRepPerLot % repGrid == 0, 'Auction floor must use the REP price grid'); "
        "if (maximumFilledLots == 0) return result;"), 'Preview guard order drift')
    require(body(engine_path, engine['finalizeUnopened']).startswith(
        "{ require(!initialized() && !finalized, 'Auction cannot be finalized'); finalized = true;"),
        'Unopened finalization guard drift')
    require(body(engine_path, engine['allocateAndRemoveFees']).startswith(
        '{ Fill memory fill = previewBid(bidId);'), 'Fee writer gate drift')
    require(body(engine_path, engine['previewBid']) == (
        "{ require(finalized, 'Auction has not been finalized'); Bid storage bid = bids[bidId]; "
        "require(bid.bidder != address(0), 'Auction bid does not exist'); uint256 before = _bidPrefix(bidId); "
        "fill.bidder = bid.bidder; fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before); "
        "fill.usedAttoEth = fill.filledLots * lotAttoEth; fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot; "
        "fill.refundAttoEth = (bid.lots - fill.filledLots) * lotAttoEth; }"), 'Position read drift')
    require(body(engine_path, engine['_acceptedPrefix']) ==
            '{ return Math.min(rawLots, clearing.filledLots); }', 'Position prefix clamp drift')
    require(body(engine_path, engine['finalize']) == (
        "{ require(initialized() && !finalized, 'Auction cannot be finalized'); "
        "require(block.timestamp >= closesAt, 'Auction bidding window has not closed'); "
        "result = previewFinalization(maximumFilledLots, floorAttoRepPerLot); clearing = result; finalized = true; "
        "emit RepairAuctionFinalized(result.attoRepPerLot, result.filledLots, "
        "result.raisedAttoEth, result.soldAttoRep); if (result.raisedAttoEth == 0) return result; "
        "withdrawnCollateral += result.raisedAttoEth; "
        "Collateral.send(collateralToken, controller, result.raisedAttoEth); }"),
        'Opened finalization terminal store and payout drift')
    require("require(!opened && block.timestamp < closesAt," in body(controller_path, controller['open']),
            'Controller one-shot opening gate drift')

    def assignments(members, field):
        declaration = members[field]['id']
        return {name: [node['rightHandSide'].get('value') for node in nodes(fn)
                       if node.get('nodeType') == 'Assignment'
                       and node.get('leftHandSide', {}).get('referencedDeclaration') == declaration]
                for name, fn in members.items()
                if any(node.get('nodeType') == 'Assignment'
                       and node.get('leftHandSide', {}).get('referencedDeclaration') == declaration
                       for node in nodes(fn))}

    require(assignments(engine, 'finalized') == {'finalize': ['true'], 'finalizeUnopened': ['true']},
            'Engine finalized flag writer drift')
    require(assignments(engine, 'closesAt') == {'startRepairAuction': [None]},
            'Engine deadline writer drift')
    require(assignments(controller, 'opened') == {'open': ['true']}, 'Controller opened flag writer drift')

    for path, name, signature, inputs in (
        (engine_path, opening['ENGINE'], 'refundBid(uint256,address,address)', ['uint256', 'address', 'address']),
        (controller_path, opening['CONTROLLER'], 'refundBid(uint256,address)', ['uint256', 'address']),
    ):
        compiled = result['contracts'][path][name]
        abi, = [item for item in compiled['abi'] if item.get('name') == 'refundBid']
        require(signature in compiled['evm']['methodIdentifiers']
                and [item['type'] for item in abi['inputs']] == inputs
                and [item['type'] for item in abi['outputs']] == ['uint256'],
                f'Refund ABI drift: {name}')
    print('PASS: engine writer census, controller routes, refund stores and ABI, checked send, preview and terminal guards', flush=True)
