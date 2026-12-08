"""Type-check the pinned Solidity bindings and replay INV-10 public claim settlement."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
BASELINE = '4d1c70a49e0753255fa42c04c5fec2d5414572a4'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('tree_clock', HERE.parent / 'TreeClock/replay.py')
tree_clock = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tree_clock)
cohort_spec = importlib.util.spec_from_file_location('cohort_clock', HERE.parent / 'CohortClock/replay.py')
cohort_clock = importlib.util.module_from_spec(cohort_spec)
cohort_spec.loader.exec_module(cohort_clock)
source = tree_clock.source
cohort_clock.source = source

DEPENDENCIES = (
    'Inv10.lean',
    'Comparison/Inv10Comparison.lean',
    'CommittedClaim/Inv10CommittedClaim.lean',
    'TreeClock/Tree.lean',
    'TreeClock/Claim.lean',
    'TreeClock/History.lean',
    'CohortClock/Suffix.lean',
    'CohortClock/Trace.lean',
    'CohortClock/ClaimHistory.lean',
)
BINDINGS = ('replay.py', 'Comparison/replay.py', 'CommittedClaim/replay.py', 'TreeClock/replay.py', 'CohortClock/replay.py')
MODULES = ('PublicClaim.lean', 'ClaimExamples.lean')


def check_public(solc):
    contracts = (source.INDEX, source.LEDGER, source.STATE, source.CLAIM, source.LIFECYCLE)
    request = {
        'language': 'Solidity',
        'sources': {f'{source.BASE}{name}.sol': {'urls': [f'{source.BASE}{name}.sol']}
                    for name in contracts},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'],
                                   source.REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    source.require(not errors, '\n'.join(errors))

    def check(contract, member, *clauses):
        path = f'{source.BASE}{contract}.sol'
        entry = output['sources'][path]
        definition, = (node for node in entry['ast']['nodes']
                       if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        function, = (node for node in definition['nodes']
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        source.require(file_id == entry['id'], f'Unexpected AST source for {member}')
        raw = (source.REPO / 'solidity' / path).read_bytes()
        tail = ' '.join(raw[start:start + size].decode().split())
        for clause in clauses:
            _, found, tail = tail.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')


    index, ledger, state, delegate, lifecycle = contracts
    check(ledger, 'materializeRepairAuctionBids', '_checkpointAccounting();',
          'positionIds[slot] = _materializeRepairAuctionBid(bidIds[slot]);')
    check(ledger, '_materializeRepairAuctionBid', 'DelegateCall.invoke(address(repairAuctionDelegate)',
          'abi.encodeCall(repairAuctionDelegate.materializeBid, (bidId))')
    check(delegate, 'materializeBid', 'auction.bidPosition(bidId);', 'address bidder = bid.bidder;',
          'owners[bidder]', 'if (repairAuctionBidClaimed[bidId]) return account.positionId;',
          'repairAuctionBidClaimed[bidId] = true;', 'state.unclaimedRepairAuctionBids -= 1;',
          'if (bid.filledLots == 0) return account.positionId;', '_settleOwner(bidder);',
          'commitmentIndex.claim(cohort.positionId)', 'auction.claimAndRemoveFees(bidId, addedEth)',
          'bid.filledLots * cohort.repPerLot', 'bid.filledLots * cohort.commitmentPerLot',
          'cohort.remainingLots -= bid.filledLots;', 'uint96 id = account.positionId;',
          'commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice)',
          'if (merged && maxPrice >= liquidationPrice && isPriceValid()) commitmentIndex.clearLiquidation(id);',
          'account.positionId = id;', 'account.feesAttoEth += ethFees;', 'return id;')
    check(state, '_settleOwner', 'owners[owner].account', 'account.positionId',
          'if (id == 0) return;', 'commitmentIndex.claim(id)', 'account.freeAttoRep += rep;',
          'retirementCashAttoRep -= rep;', 'account.feesAttoEth += ethFees;',
          'if (commitment == 0) account.positionId = 0;')
    check(index, 'claim', '_touch(id);', 'leaf.retired && !position.retiredRepClaimed',
          'position.retiredRepClaimed = true;', 'ethFees = leaf.ethFees;', 'leaf.ethFees = 0;',
          'if (!leaf.retired) commitment = leaf.commitment;')
    check(index, 'moveRepairAuctionShare', 'require(id != receiverId,', '_touch(id);',
          '(from.healthEpoch, source.healthyMutationEpoch);', 'if (receiverId == 0) receiverId = _create',
          '_touch(receiverId);', 'Math.max(to.healthEpoch, receiver.healthyMutationEpoch)',
          'if (observed == healthObservationEpoch && receiverMaxPrice < observedPrice)',
          'mutation = --observed;', 'auctionStartFloors[receiverId] = CheckedCast.toUint48(block.timestamp);',
          'delete liquidationPenalties[receiverId];', '_detach(receiver.batch, receiver.node);',
          'to.rep += rep;', 'to.commitment += commitment;', 'to.price = receiverMaxPrice;',
          '_reinsert(receiver);', 'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;')
    check(index, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')
    check(ledger, 'ownerAccount', 'owners[owner].account')
    for member in ('liquidationPenaltyPaid', 'liquidationStarted', 'liquidationElapsed'):
        check(ledger, member, f'commitmentIndex.{member}(id)')
    check(index, '_distressObservation', 'positions[id].node', 'cursor == 0 || leaf.commitment == 0 || leaf.retired || leaf.price >= observedPrice',
          'Math.max(healthEpoch(id), positions[id].healthyMutationEpoch)',
          'if (epoch == healthObservationEpoch) return 0;', 'return epoch + 1;')
    check(index, '_auctionStart', 'Math.max(observationTimes[observation], auctionStartFloors[id])')
    check(index, 'liquidationStarted', '_distressObservation(id)', 'observation == 0 ? 0',
          'Math.max(_auctionStart(id, observation), distressRestart)')
    check(index, 'liquidationElapsed', '_distressObservation(id)', 'observation == 0 ? 0',
          'block.timestamp - _auctionStart(id, observation)')
    check(index, 'liquidationPenaltyPaid', '_penaltyPaid(id, _distressObservation(id))')
    check(index, '_penaltyPaid', 'liquidationPenalties[id].started == observationTimes[observation]',
          '? liquidationPenalties[id].paidAttoRep', ': 0;')
    check(ledger, 'takeOver', '_requireOpen();', '_checkpointAccounting();', 'return _takeOver(id, commitment,')
    check(ledger, '_takeOver', 'DelegateCall.invoke(address(lifecycleDelegate)',
          'abi.encodeCall(lifecycleDelegate.takeOver, (id, commitment,')
    check(lifecycle, 'takeOver', 'commitmentIndex.takeover(id, repairAuctionCohort.positionId, receiverOwner,',
          '_settleOwner(receiverOwner);', 'existing.rep + receiverFreePrincipalAttoRep + takeoverReward >= requiredReceiverPrincipalAttoRep',
          '_transferTakeoverPosition(id, commitment, debit, receiver, existing, plan, receiverOwner,',
          'if (plan.remainingMaxPrice >= liquidationPrice) commitmentIndex.clearLiquidation(id);')
    check(index, 'takeover', '_distressObservation(id)', 'block.timestamp - _auctionStart(id, observation)',
          '_penaltyPaid(id, observation)', 'cured = cure(',
          'Math.mulDiv(source.rep + penaltyPaid, Math.min(elapsed, LIQUIDATION_AUCTION_DURATION), LIQUIDATION_AUCTION_DURATION)',
          'vestedPenalty > penaltyPaid ? vestedPenalty - penaltyPaid : 0',
          'liquidationPenalties[id] = LiquidationPenalty(observationTimes[observation], penaltyPaid + takeoverReward);')


PROP = frozenset({'propext'})
QUOT = PROP | {'Quot.sound'}
CHOICE = QUOT | {'Classical.choice'}
AXIOMS = {
    'PublicClaim.lean': {
        'prestate_read': frozenset(),
        # Lean 4.36: same statement; Quot.sound no longer used (4.28 {propext, Quot.sound}).
        'first_claim_writes': PROP,
        # Lean 4.36: same statement; Quot.sound no longer used (4.28 {propext, Quot.sound}).
        'recorded_winning_write': PROP,
        # Lean 4.36: same statement; Quot.sound no longer used (4.28 {propext, Quot.sound}).
        'repeat_claim': PROP,
        'post_penalty_record': PROP,
        # Lean 4.36: same statement; Quot.sound no longer used (4.28 {propext, Quot.sound}).
        'poststate_read': PROP,
        'open_receiver': CHOICE,
        # Lean 4.36 / PR3: same statement; the proof no longer uses Classical.choice
        # (4.28 report {propext, Quot.sound, Classical.choice}; 4.36 report {propext, Quot.sound}).
        'standalone_receiver': QUOT,
        'represented_receiver_write': CHOICE,
    },
    'ClaimExamples.lean': {
        'prior_partial_takeover': frozenset(),
        'distinct_represented_stamps': PROP,
        'root_unique': PROP,
        'cohort_trace_fixture': QUOT,
        'winning_fixture': frozenset(),
        'open_fixture_via_writes': CHOICE,
        'reinserted_fixture': CHOICE,
        'paid_fixture': PROP,
        'standalone_fixture': PROP,
    },
}


def audit(path, output):
    expected = AXIOMS[path.name].copy()
    proof = path.read_text()
    names = set(re.findall(r'^(?:private )?theorem (\w+)', proof, re.M))
    requests = re.findall(r'^#print axioms (\w+)$', proof, re.M)
    source.require(names == expected.keys() and sorted(requests) == sorted(expected),
                   f'{path.name}: incomplete local axiom specification')
    for line in output.splitlines():
        match = re.fullmatch(
            r"'(?:_private\.\w+\.\d+\.)?Inv10\.ClaimSettlement\.(\w+)' "
            r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line,
        )
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        actual = frozenset(axioms.split(', ')) if axioms else frozenset()
        source.require(name in expected and actual == expected[name], f'Unexpected axiom report: {line}')
        del expected[name]
    source.require(not expected, f'{path.name}: missing axiom reports {sorted(expected)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    source.require('Version: 0.8.35+commit.47b9dedd.' in source.run([solc, '--version'], text=True),
                   'Expected native solc 0.8.35')
    source.require(source.run([lean, '--version'], text=True).startswith('Lean (version 4.36.0,'),
                   'Expected Lean 4.36.0')
    source.BASELINE = tree_clock.claim.BASELINE = BASELINE
    for name in (*DEPENDENCIES, *BINDINGS):
        path = HERE.parent / name
        relative = path.relative_to(source.REPO).as_posix()
        source.require(PR3.matches(relative, source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                                   path.read_bytes()),
                       f'Proof dependency drift: {relative}')
    constants = source.source_projection(solc)
    tree_clock.claim.comparison.check_activation(solc)
    tree_clock.claim.check_claim(solc)
    tree_clock.check_tree(solc)
    cohort_clock.check_transition_clauses(solc)
    check_public(solc)

    with TemporaryDirectory(prefix='inv10-claim-settlement-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        proofs = [*(HERE.parent / name for name in DEPENDENCIES), *(HERE / name for name in MODULES)]
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        for path in [work / 'Inv10Source.lean', *proofs]:
            target = work / path.name
            if target != path:
                shutil.copyfile(path, target)
            proof = source.run([lean, '-DwarningAsError=true', '-o', f'{path.stem}.olean', path.name],
                               work, env=env, text=True)
            if path.parent == HERE:
                audit(path, proof)
                print(proof, end='')
            elif path.parent.name == 'CohortClock':
                cohort_clock.audit(path, proof)
            else:
                tree_clock.audit(path, proof)
    print('INV-10 claim settlement source bindings and strict Lean replay passed')


if __name__ == '__main__':
    main()
