"""Replay the source-bound INV-10 public claim comparison."""

import importlib.util
import json
from pathlib import Path
import re
import sys

sys.dont_write_bytecode = True

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('settlement', HERE.parent / 'ClaimSettlement/replay.py')
settlement = importlib.util.module_from_spec(spec)
spec.loader.exec_module(settlement)
settlement.BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
settlement.DEPENDENCIES += ('ClaimSettlement/PublicClaim.lean',)
settlement.BINDINGS += ('ClaimSettlement/replay.py',)
settlement.MODULES = ('ClaimComparison.lean', 'Fixtures.lean')
source = settlement.source
inherited_public = settlement.check_public
inherited_audit = settlement.tree_clock.audit


def audit_inherited(path, output):
    if path.name == 'PublicClaim.lean':
        settlement_audit(path, output)
    else:
        inherited_audit(path, output)


settlement_audit = settlement.audit
settlement.tree_clock.audit = audit_inherited


def check_public(solc):
    inherited_public(solc)
    auction = source.AUCTION
    # Main merged the bid engine into the clone repair auction (#1923).
    engine = auction
    oracle_math = 'OraclePriceMath'
    names = (auction, source.LEDGER, source.CLAIM, source.INDEX, oracle_math, 'SecurityPoolForkCoordinator')
    sources, contents = source.compile_closure(solc, [f'{source.BASE}{name}.sol' for name in names])
    output = {'sources': sources}

    def check(contract, member, *clauses, free=False):
        path = f'{source.BASE}{contract}.sol'
        entry = output['sources'][path]
        nodes = entry['ast']['nodes']
        if not free:
            definition, = (node for node in nodes
                           if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
            nodes = definition['nodes']
        function, = (node for node in nodes
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        source.require(file_id == entry['id'], f'Unexpected AST source for {member}')
        tail = ' '.join(contents[file_id][start:start + size].decode().split())
        for clause in clauses:
            _, found, tail = tail.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')

    check(oracle_math, 'conservativePrice',
          'Math.mulDiv(price, OPEN_ORACLE_PERCENTAGE_PRECISION, OPEN_ORACLE_PERCENTAGE_PRECISION - uncertainty, Math.Rounding.Ceil)')
    check(oracle_math, 'liquidationPrice',
          'Math.mulDiv(price, OPEN_ORACLE_PERCENTAGE_PRECISION, OPEN_ORACLE_PERCENTAGE_PRECISION + uncertainty)')
    math_path = f'solidity/{source.BASE}{oracle_math}.sol'
    source.require((source.REPO / math_path).read_bytes() ==
                   source.run(['git', 'cat-file', 'blob', f'{settlement.BASELINE}:{math_path}']),
                   f'Source drift: {math_path}')
    feed = f'solidity/{source.BASE}SharedPoolPriceFeed.sol'
    feed_raw = (source.REPO / feed).read_bytes()
    source.require(feed_raw == source.run(['git', 'cat-file', 'blob', f'{settlement.BASELINE}:{feed}']),
                   f'Source drift: {feed}')
    source.require(b'OraclePriceMath.conservativePrice(lastPrice, targetPriceErrorForDispute)' in feed_raw,
                   'Feed conservative price must use the canonical quote and uncertainty')
    check(auction, 'submitBid', 'bidId = ++bidCount;',
          'bids[bidId] = Bid({bidder: msg.sender, settled: false, claimed: false, lots: lots,',
          'Collateral.pull(collateralToken, msg.sender, address(this), lots * lot)',
          'capital.registerRepairAuctionBidder(msg.sender)')
    check(source.LEDGER, 'registerRepairAuctionBidder', 'repairAuctions(universeId())',
          'owners[bidder].unclaimedRepairAuctionBids += 1;')
    check(source.LEDGER, 'installRepairAuctionCohort',
          'abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.install, (adapter, lots, repPerLot, commitmentPerLot))')
    check(source.CLAIM, '_repairAuction', 'ISecurityPoolForkCoordinator(authority).repairAuctions(universe)')
    check(auction, 'bidPosition', 'return BidPosition(bid.bidder, 0, bid.claimed);', 'previewBid(bidId)',
          'return BidPosition(fill.bidder, fill.filledLots, bid.claimed);')
    check(engine, 'previewBid', "require(finalized, 'Auction has not been finalized');",
          'Bid storage bid = bids[bidId];', 'uint256 before = _bidPrefix(bidId);', 'fill.bidder = bid.bidder;',
          'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);',
          'fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot;')
    check(engine, '_acceptedPrefix', 'return Math.min(rawLots, clearing.filledLots);')
    check(auction, 'finalize', '_lotFloor(feed.conservativePrice())',
          '_clear(eligible ? targetLots : 0, floorAttoRepPerLot)', 'clearing = result;')
    check(auction, '_lotFloor',
          'requiredRepOf(lotAttoEth, price, securityMultiplierBps, SecurityPoolUtils.BPS_DENOMINATOR)',
          'Math.ceilDiv(required, repGrid) * repGrid')
    # The coordinator installs the same clearing and lot size it finalized.
    check('SecurityPoolForkCoordinator', '_settleBranchRepairAuction', 'branch.repairAuction;',
          'result = repairAuction.finalize();', 'if (result.filledLots != 0)',
          'capital.installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());')
    check(source.CLAIM, 'install', 'mulmod(repPerLot, SecurityPoolUtils.BPS_DENOMINATOR, multiplier) == 0',
          'lots * repPerLot', 'lots * commitmentPerLot',
          'maximumHealthyPriceOf(repPerLot, commitmentPerLot, multiplier)',
          'commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)',
          'positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot')
    check(source.CLAIM, 'claimBid', '_repairAuction(forkAuthority, universeId())',
          'auction.claimBid(bidId)', '_settleOwner(bidder)', 'uint96 id = account.positionId;',
          'commitmentIndex.accountOf(id)',
          'maximumHealthyPriceOf(current.rep + principal, current.commitment + commitment,',
          'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)')
    check(source.INDEX, 'maximumHealthyPriceOf', 'return repBackedAmount(rep, multiplier, commitment);', free=True)
    check(source.INDEX, 'takeover', '_distressObservation(id)', '_auctionStart(id, observation)',
          '_penaltyPaid(id, observation)', 'cured = cure(', 'source = accountOf(id);',
          'Math.mulDiv(source.rep + penaltyPaid, Math.min(elapsed, LIQUIDATION_AUCTION_DURATION), LIQUIDATION_AUCTION_DURATION)',
          'vestedPenalty > penaltyPaid ? vestedPenalty - penaltyPaid : 0',
          'Math.mulDiv(availableTakeoverReward, commitment, fullCommitment)')


PROP = settlement.PROP
QUOT = settlement.QUOT
CHOICE = settlement.CHOICE
AXIOMS = {
    'ClaimComparison.lean': {
        'alone_empty': PROP,
        'alone_run': PROP,
        'alone_winner': frozenset(),
        'recorded_claim_pair': PROP,
        'history_at_checkpoint': QUOT,
        'merged_read': QUOT,
        'readAt_elapsed': PROP,
        'claimOne_now': PROP,
        'matched_claim_reads': CHOICE,
        'fresh_read_reward': QUOT,
        'healthy_claim_read': QUOT,
        'same_price_relapse_read': QUOT,
    },
    'Fixtures.lean': {
        'winning': PROP,
        'unique': PROP,
        'traced': QUOT,
        'acceptedReceiver': frozenset(),
        'fresh_claim_fixture': CHOICE,
        'healthy_claim_fixture': QUOT,
        'fresh_reward_fixture': CHOICE,
        'same_price_relapse_fixture': QUOT,
        'rejected_timing_fixture': PROP,
        'distinct_principal_fixture': PROP,
    },
}


def audit(path, output):
    expected = AXIOMS[path.name]
    proof = path.read_text()
    names = re.findall(r'^(?:private )?theorem (\w+)', proof, re.M)
    requests = re.findall(r'^#print axioms (\w+)$', proof, re.M)
    source.require(sorted(names) == sorted(requests) == sorted(expected),
                   f'{path.name}: incomplete local axiom specification')
    actual = {}
    for line in output.splitlines():
        match = re.fullmatch(
            r"'(?:_private\.\w+\.\d+\.)?Inv10\.ClaimComparison\.(\w+)' "
            r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line,
        )
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        source.require(name not in actual, f'Duplicate axiom report: {line}')
        actual[name] = frozenset(axioms.split(', ')) if axioms else frozenset()
    source.require(actual == expected, f'{path.name}: unexpected axioms {actual}')


settlement.audit = audit
settlement.check_public = check_public

if __name__ == '__main__':
    settlement.HERE = HERE
    settlement.main()
    print('INV-10 matched claim comparison source bindings and strict Lean replay passed')
