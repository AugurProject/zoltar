"""Type-check the pinned Solidity sources and replay only the INV-10 projection."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
CATALOGUE = 'docs/reference/invariants.html'
BASE = 'contracts/statoblast/'
INDEX = 'SecurityPoolCommitmentIndex'
TREE = 'SecurityPoolCommitmentTree'
LEDGER = 'SecurityPoolCapitalLedger'
STATE = 'SecurityPoolCapitalState'
CLAIM = 'SecurityPoolCapitalRepairAuctionDelegate'
LIFECYCLE = 'SecurityPoolCapitalLifecycleDelegate'
AUCTION = 'SecurityPoolRepairAuction'
RESULTS = {
    'lot_accounting', 'capital_conserved', 'aligned_lot_price', 'split_inherits', 'merge_independent',
    'still_distressed', 'newly_distressed', 'fresh_vesting', 'healthy_merge_clears',
    'new_position', 'next_adverse', 'same_price_relapse',
    'continuous_relapse', 'relapse_abca',
    'full_vesting_requires_hour', 'merge_no_faster_than_split', 'healthy_observation_stamps',
}


def run(args, cwd=REPO, **kwargs):
    try:
        return subprocess.check_output(args, cwd=cwd, **kwargs)
    except subprocess.CalledProcessError as error:
        if error.output:
            print(error.output if isinstance(error.output, str) else error.output.decode(), end='')
        raise SystemExit(error.returncode) from error


def require(condition, message):
    if not condition:
        raise SystemExit(message)


# The branch carries one test-only difference from main: the INV-35 harness wrapper added
# by f8787e6eb6. It is pinned here by content and is outside the compiled closure.
BRANCH_ONLY = {
    'solidity/contracts/trading/test/TwoWayConstantProductMathHarness.sol':
        'ee717e0a1b4214a388f67fba13c3786b45e7213f',
}


def require_pinned(paths):
    """Pin the proof dependencies a sub-replay reuses by content. Main, the source baseline,
    has no formal tree, so the reviewed digests are recorded in dependencies.sha256."""
    pins = {}
    for line in (HERE / 'dependencies.sha256').read_text().splitlines():
        digest, path = line.split('  ', 1)
        pins[path] = digest
    for path in paths:
        relative = Path(path).resolve().relative_to(REPO).as_posix()
        actual = hashlib.sha256(Path(path).read_bytes()).hexdigest()
        require(pins.get(relative) == actual, f'Proof dependency drift: {relative}')


def compile_closure(solc, roots, extra_settings=None):
    """Compile the main profile, check the snapshot against BASELINE and return the
    roots' import closure as (sources, contents by source id)."""
    drift = run(['git', 'diff', '--name-only', BASELINE, '--', 'solidity/contracts', CATALOGUE]).decode().split()
    for path in drift:
        require(path in BRANCH_ONLY and run(['git', 'hash-object', path]).decode().strip() == BRANCH_ONLY[path],
                f'Source drift from {BASELINE}: {path}')
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import main_compiler_sources
    # The main compiler profile, as solidity/ts/compile.ts builds it.
    profile = main_compiler_sources(REPO / 'solidity')
    request = {
        'language': 'Solidity',
        'sources': {path: {'content': text} for path, text in profile.items()},
        'settings': {**(extra_settings or {}), 'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(run([solc, '--standard-json'], REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    compiled = output['sources']
    closure, pending = set(), list(roots)
    while pending:
        path = pending.pop()
        if path not in closure:
            closure.add(path)
            pending += [node['absolutePath'] for node in compiled[path]['ast']['nodes']
                        if node['nodeType'] == 'ImportDirective']
    sources = {path: compiled[path] for path in closure}
    contents = {}
    for path, entry in sources.items():
        if not path.startswith('@'):
            relative = f'solidity/{path}'
            require((REPO / relative).read_bytes() == run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                    f'Compiler input drift: {relative}')
        contents[entry['id']] = profile[path].encode()
    return sources, contents


def source_projection(solc):
    roots = [f'{BASE}{name}.sol' for name in (INDEX, LEDGER, CLAIM, LIFECYCLE, AUCTION)]
    sources, contents = compile_closure(solc, roots)

    def fragment(node):
        start, size, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + size].decode().split())

    def member(contract, name, free=False):
        nodes = sources[f'{BASE}{contract}.sol']['ast']['nodes']
        if not free:
            nodes, = (node['nodes'] for node in nodes
                      if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        node, = (node for node in nodes if node.get('name') == name)
        return node

    def check(contract, name, *clauses, free=False):
        body = fragment(member(contract, name, free)['body'])
        for clause in clauses:
            _, found, body = body.partition(clause)
            require(found, f'{contract}.{name} missing ordered source clause: {clause}')

    check(LEDGER, 'claimRepairAuctionBids', '_checkpointAccounting();',
          '_claimRepairAuctionBid(bidIds[slot])')
    check(LEDGER, 'takeOverRepairAuctionBid', '_claimRepairAuctionBid(bidId);', '_takeOver(id,')
    check(LEDGER, '_claimRepairAuctionBid',
          'abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.claimBid, (bidId))')
    check(CLAIM, 'install',
          'mulmod(repPerLot, SecurityPoolUtils.BPS_DENOMINATOR, multiplier) == 0',
          'maximumHealthyPriceOf(repPerLot, commitmentPerLot, multiplier)',
          'commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0)')
    # The auction owns the claimed flag; the delegate reads it from the claim result.
    check(CLAIM, 'claimBid', 'auction.claimBid(bidId);', 'address bidder = bid.bidder;', 'owners[bidder]',
          'if (bid.claimed) return account.positionId;', 'state.unclaimedRepairAuctionBids -= 1;',
          'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
          'commitmentIndex.claim(cohort.positionId)',
          'uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;',
          'bid.filledLots * cohort.repPerLot', 'bid.filledLots * cohort.commitmentPerLot',
          'cohort.remainingLots -= bid.filledLots;', 'uint96 id = account.positionId;',
          'maximumHealthyPriceOf(current.rep + principal, current.commitment + commitment,',
          'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
          'if (merged && maxPrice >= liquidationPrice && isPriceValid()) commitmentIndex.clearLiquidation(id);',
          'account.positionId = id;', 'account.feesAttoEth += ethFees;')
    check(AUCTION, 'bidPosition', 'if (!finalized)', 'require(bid.settled,', 'return BidPosition(bid.bidder, 0, bid.claimed);',
          'Fill memory fill = previewBid(bidId);', 'return BidPosition(fill.bidder, fill.filledLots, bid.claimed);')
    check(AUCTION, 'claimBid', 'position = bidPosition(bidId);', 'if (position.claimed) return position;',
          'bids[bidId].claimed = true;')
    check(STATE, '_settleOwner', 'commitmentIndex.claim(id)', 'if (commitment == 0) account.positionId = 0;')
    check(STATE, 'isPriceValid', 'return block.timestamp < priceValidUntil;')
    check(INDEX, 'moveRepairAuctionShare', '_touch(id);',
          'Math.mulDiv(from.rep, commitment, from.commitment) == rep',
          '(from.healthEpoch, source.healthyMutationEpoch)', 'from.rep -= rep;', 'from.commitment -= commitment;',
          'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
          '_touch(receiverId);', 'mutation = observed = uint64(Math.max(to.healthEpoch, receiver.healthyMutationEpoch));',
          'if (observed == healthObservationEpoch && receiverMaxPrice < observedPrice)',
          'mutation = --observed;', 'auctionStartFloors[receiverId] = CheckedCast.toUint48(block.timestamp);',
          'delete liquidationPenalties[receiverId];', 'to.rep += rep;', 'to.commitment += commitment;',
          'to.price = receiverMaxPrice;', 'if (receiver.batch != 0) to.retainedCommitment += commitment;',
          'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;')
    check(INDEX, '_distressObservation', 'leaf.price >= observedPrice) return 0;',
          'Math.max(healthEpoch(id), positions[id].healthyMutationEpoch)',
          'if (epoch == healthObservationEpoch) return 0;', 'return epoch + 1;')
    check(INDEX, '_auctionStart', 'Math.max(observationTimes[observation], auctionStartFloors[id])')
    check(INDEX, 'liquidationStarted', 'observation == 0 ? 0 : uint48(Math.max(_auctionStart(id, observation), distressRestart))')
    check(INDEX, 'liquidationElapsed', 'observation == 0 ? 0 : block.timestamp - _auctionStart(id, observation)')
    check(INDEX, '_penaltyPaid', 'liquidationPenalties[id].started == observationTimes[observation]',
          '? liquidationPenalties[id].paidAttoRep : 0')
    check(INDEX, 'takeover', 'uint64 observation = _distressObservation(id);',
          'uint256 elapsed = block.timestamp - _auctionStart(id, observation);', '_penaltyPaid(id, observation)',
          'Math.mulDiv(source.rep + penaltyPaid, Math.min(elapsed, LIQUIDATION_AUCTION_DURATION), LIQUIDATION_AUCTION_DURATION)',
          'vestedPenalty > penaltyPaid ? vestedPenalty - penaltyPaid : 0')
    check(INDEX, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')
    for entry in ('create', 'importPosition', 'split'):
        check(INDEX, entry, '_create(owner,' if entry != 'split' else '_create(receiver,')
    check(INDEX, '_create', 'id = ++lastPositionId;', 'healthEpoch: 0',
          'healthyMutationEpoch: healthObservationEpoch', '_insert(batch, node);')
    check(INDEX, 'restartLiquidationClock', 'distressRestart = CheckedCast.toUint48(block.timestamp);')
    check(INDEX, 'observeHealthy', '++healthObservationEpoch', 'observationTimes[epoch] = uint48(block.timestamp);',
          'observedPrice = price;', '_observeHealthy(roots[0]', '_observeHealthy(_currentRoot()', '_observeHealthy(roots[nextBatch]')
    check(TREE, '_observeHealthy', 'if (node.price >= price)', 'node.healthEpoch = epoch;')
    check(TREE, 'healthEpoch', 'if (epoch < node.healthEpoch) epoch = node.healthEpoch;')
    check(TREE, '_push', 'if (left.healthEpoch < node.healthEpoch) left.healthEpoch = node.healthEpoch;',
          'if (right.healthEpoch < node.healthEpoch) right.healthEpoch = node.healthEpoch;', 'node.healthEpoch = 0;')
    check(TREE, '_touch', 'while (depth != 0) _push(path[--depth]);')
    check(LIFECYCLE, 'acceptPrice', 'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);',
          'commitmentIndex.restartLiquidationClock();', 'if (!importing) commitmentIndex.observeHealthy(liquidationPrice);')
    check(LIFECYCLE, 'finishForkImport', 'commitmentIndex.sealImports();', 'importing = false;',
          'if (isPriceValid()) commitmentIndex.observeHealthy(liquidationPrice);')
    check(INDEX, 'repBackedAmount',
          'Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor)',
          free=True)
    check(INDEX, 'maximumHealthyPriceOf', 'return repBackedAmount(rep, multiplier, commitment);', free=True)

    def literal(contract, name, unit=None):
        value = member(contract, name)['value']
        require(value['nodeType'] == 'Literal' and value.get('subdenomination') == unit,
                f'Unexpected literal: {contract}.{name}')
        base, _, exponent = value['value'].replace('_', '').partition('e')
        return int(base) * 10 ** int(exponent or '0')

    duration = 3600 * literal(INDEX, 'LIQUIDATION_AUCTION_DURATION', 'hours')
    return (
        'namespace Inv10\n'
        f'def auctionDuration : Nat := {duration}\n'
        f'def bps : Nat := {literal("SecurityPoolUtils", "BPS_DENOMINATOR")}\n'
        f'def pricePrecision : Nat := {literal("SecurityPoolUtils", "PRICE_PRECISION")}\n'
        'end Inv10\n'
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.39')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    require('Version: 0.8.39+commit.ce47f2c8.' in run([solc, '--version'], text=True), 'Expected solc 0.8.39')
    require(run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')

    with TemporaryDirectory(prefix='inv10-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(source_projection(solc))
        shutil.copyfile(HERE / 'Inv10.lean', work / 'Inv10.lean')
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        command = [lean, '-DwarningAsError=true']
        subprocess.run([*command, '-o', 'Inv10Source.olean', 'Inv10Source.lean'], cwd=work, env=env, check=True)
        proof = run([*command, 'Inv10.lean'], work, env=env, text=True)
    print(proof, end='')
    remaining = set(RESULTS)
    for line in proof.splitlines():
        match = re.fullmatch(r"'Inv10\.([^']+)' (?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        require(name in remaining and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        remaining.remove(name)
    require(not remaining, f'Missing axiom reports: {sorted(remaining)}')
    print('INV-10 source bindings and Lean checks passed')


if __name__ == '__main__':
    main()
