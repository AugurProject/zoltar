"""Replay the scoped INV-10 receiver history against its pinned Solidity sources."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASELINE = '6bfeb5523c27a6834274111d0ce1239052b445a6'


def pin(path):
    relative = path.relative_to(REPO).as_posix()
    expected = subprocess.check_output(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}'], cwd=REPO)
    if not PR3.matches(relative, expected, path.read_bytes()):
        raise SystemExit(f'Baseline drift: {relative}')


def load(name, path):
    pin(path)
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def check_writers(source, solc):
    contracts = (source.INDEX, source.LEDGER, 'SecurityPoolCapitalLifecycleDelegate')
    request = {
        'language': 'Solidity',
        'sources': {f'{source.BASE}{name}.sol': {'urls': [f'{source.BASE}{name}.sol']}
                    for name in contracts},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'],
                                   REPO / 'solidity', input=json.dumps(request).encode()))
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
        raw = (REPO / 'solidity' / path).read_bytes()
        tail = ' '.join(raw[start:start + size].decode().split())
        for clause in clauses:
            _, found, tail = tail.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')

    index = source.INDEX
    check(index, 'replace', '_touch(id);', '_detach(position.batch, position.node);',
          'leaf.commitment = commitment;', 'leaf.price = maxHealthyPrice;', '_reinsert(position);')
    check(index, 'transferTo', "require(sourceId != receiverId, 'Same commitment position');",
          '_touch(sourceId);', '_touch(receiverId);',
          "require(receiver.batch == 0 || source.batch == receiver.batch, 'Commitment cohorts differ');",
          '!from.retired && !to.retired && to.commitment != 0',
          "require(commitment != 0 && commitment <= from.commitment && rep <= from.rep, 'Invalid commitment transfer');",
          "require(commitment != from.commitment || rep == from.rep, 'Residual REP has no commitment');",
          '_detach(source.batch, source.node);', '_detach(receiver.batch, receiver.node);',
          'from.commitment -= commitment;', 'from.price = sourceMaxPrice;',
          'to.commitment += commitment;', 'to.price = receiverMaxPrice;',
          'uint256 transferredRemaining = _transferRemaining(from, from.commitment);',
          'if (receiver.batch != 0 && to.retainedCommitment + transferredRemaining >= minimumCommitment)',
          'to.retainedCommitment += transferredRemaining;', '_reinsert(source);', '_reinsert(receiver);')
    check(index, '_transferRemaining', 'if (source.retainedCommitment > commitment)',
          'transferred = source.retainedCommitment - commitment;', 'source.retainedCommitment = commitment;')
    check(index, 'moveRepairAuctionShare', '_touch(id);',
          '(uint64 observed, uint64 mutation) = (from.healthEpoch, source.healthyMutationEpoch);',
          '_detach(0, source.node);', 'from.commitment -= commitment;', '_reinsert(source);',
          'if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0, 0);',
          'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;', 'return receiverId;')
    check(index, '_reinsert', 'leaf.retainedCommitment != 0 && leaf.commitment <= leaf.retainedCommitment',
          'position.batch = 0;', 'if (leaf.commitment != 0) _insert(position.batch, position.node);')
    check(index, 'cure', 'if (supported >= account.commitment)',
          'positions[id].healthyMutationEpoch = healthObservationEpoch;', 'return result;',
          'if ((ownerExit || target != 0) && reduction < minimumCommitment)',
          'return result;', 'if (removed != 0)', 'replace(id, 0, 0, 0);',
          'replace(id, account.rep, remaining, repBackedAmount(account.rep, multiplier, remaining));',
          'if (remaining <= supported) positions[id].healthyMutationEpoch = healthObservationEpoch;')
    check(index, 'retire', 'if (preview.status == RetirementStatus.NotRetiring) return result;',
          '_touch(id);', '_promote();', 'if (preview.status != RetirementStatus.Ready) return result;',
          '_detach(position.batch, position.node);', 'if (leaf.retainedCommitment == 0)',
          'leaf.retired = true;', 'leaf.commitment = leaf.retainedCommitment;', '_reinsert(position);')
    check(index, 'restartLiquidationClock', 'distressRestart = CheckedCast.toUint48(block.timestamp);')
    check(index, 'takeover', 'uint64 observation = _distressObservation(id);',
          'uint256 penaltyPaid = _penaltyPaid(id, observation);', 'cured = cure(',
          'if (cured.removed != 0 && (source.commitment == 0 || source.maxHealthyPrice >= repairPrice))',
          'liquidationPenalties[id] = LiquidationPenalty(observationTimes[observation], penaltyPaid + takeoverReward);')
    check(source.LEDGER, '_replace', 'commitmentIndex.replace(id, rep, commitment, maxPrice);',
          'if (commitment == 0 || (isPriceValid() && maxPrice >= liquidationPrice))',
          'commitmentIndex.clearLiquidation(id);')
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    check(lifecycle, '_replaceAndClear', 'commitmentIndex.replace(id, rep, commitment, maxPrice);',
          'if (maxPrice >= liquidationPrice) commitmentIndex.clearLiquidation(id);')
    check(lifecycle, 'takeOver', 'receiverId = _transferTakeoverPosition(',
          'if (plan.remainingMaxPrice >= liquidationPrice) commitmentIndex.clearLiquidation(id);')
    check(lifecycle, '_transferTakeoverPosition', 'if (receiverId == 0)',
          'commitmentIndex.split(', 'else commitmentIndex.transferTo(',
          '_replaceAndClear(receiverId, receiverPrincipalAttoRep, receiverCommitmentAttoEth, maxPrice);')
    check(index, 'claim', '_touch(id);', 'position.retiredRepClaimed = true;', 'leaf.ethFees = 0;')
    check(index, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')


PROP = frozenset({'propext'})
QUOT = PROP | {'Quot.sound'}
CHOICE = QUOT | {'Classical.choice'}
AXIOMS = {
    # Lean 4.36 core: Lean.Grind.instIsPreorderNat adds Quot.sound; same statement (4.28 {propext}).
    'birth_valid': frozenset({'propext', 'Quot.sound'}),
    'seal_valid': QUOT,
    # Lean 4.36 core: Lean.Grind.instIsPreorderNat adds Quot.sound; same statement (4.28 {propext}).
    'detach_selected': frozenset({'propext', 'Quot.sound'}),
    'merge_bound': CHOICE,
    'step_valid': CHOICE,
    'replay': CHOICE,
    'history_id': PROP,
    'selected_epoch': CHOICE,
    'latest_after_healthy': QUOT,
    'step_after_cutoff': QUOT,
    'history_after_cutoff': CHOICE,
    'history_report_epoch': PROP,
    'adverse_at_or_before': QUOT,
    'step_timed': QUOT,
    'history_timed': CHOICE,
    'history_write_time': PROP,
    'history_keeps_time': QUOT,
    'selected_owner_read': CHOICE,
    'same_price_exclusion': CHOICE,
    'recovery_rekey_fixture': CHOICE,
    'transfer_reports': PROP,
    'mismatched_reports': PROP,
    # Lean 4.36 core: Lean.Grind.instIsPreorderNat adds Quot.sound; same statement (4.28 {propext}).
    'transfer_rows': frozenset({'propext', 'Quot.sound'}),
    'transfer_distinct_batches': PROP,
    'transfer_distinct_batch_fixture': CHOICE,
    'transfer_same_batch_fixture': CHOICE,
    'fold_max': PROP,
    'path_stamp': QUOT,
    'selected_receiver': CHOICE,
    'cohort_frame': PROP,
    'winning_credit': CHOICE,
    'history_append': PROP,
    'claim_then_recovery': CHOICE,
    'transfer_then_claim_and_recovery': CHOICE,
    'winning_birth': CHOICE,
    'standalone_then_merge': CHOICE,
    'winning_receiver': CHOICE,
    'winning_fresh_timing': CHOICE,
}


def audit(source, proof, output):
    names = re.findall(r'^theorem (\w+)', proof.read_text(), re.M)
    requests = re.findall(r'^#print axioms (\w+)$', proof.read_text(), re.M)
    actual = {}
    for line in output.splitlines():
        match = re.fullmatch(r"'Inv10\.ReceiverHistory\.(\w+)' "
                             r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        source.require(name not in actual, f'Duplicate axiom report: {line}')
        actual[name] = frozenset(axioms.split(', ')) if axioms else frozenset()
    source.require(sorted(names) == sorted(requests) == sorted(AXIOMS) and actual == AXIOMS,
                   f'Unexpected axiom audit: {actual}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    for name in ('replay.py', 'Comparison/replay.py', 'CommittedClaim/replay.py', 'TreeClock/replay.py',
                 'CohortClock/replay.py', 'ClaimSettlement/replay.py'):
        pin(HERE.parent / name)
    comparison = load('claim_comparison', HERE.parent / 'ClaimComparison/replay.py')
    first = load('first_observation', HERE.parent / 'FirstObservation/replay.py')
    birth = load('birth_writes', HERE.parent / 'BirthWrites/replay.py')
    settlement = comparison.settlement
    source = settlement.source
    birth.source = first.source = source
    birth.REPO = REPO
    birth.BASELINE = first.BASELINE = settlement.BASELINE = source.BASELINE = BASELINE
    settlement.tree_clock.claim.BASELINE = BASELINE

    source.require('Version: 0.8.35+commit.47b9dedd.' in source.run([solc, '--version'], text=True),
                   'Expected native solc 0.8.35')
    source.require('commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9' in source.run([lean, '--version'], text=True),
                   'Expected Lean 4.36.0')
    dependencies = (*settlement.DEPENDENCIES, 'FirstObservation/First.lean', 'BirthWrites/BirthWrites.lean',
                    'ClaimComparison/ClaimComparison.lean')
    proofs = [HERE.parent / name for name in dependencies]
    for path in proofs:
        pin(path)
    constants = source.source_projection(solc)
    settlement.tree_clock.claim.comparison.check_activation(solc)
    settlement.tree_clock.claim.check_claim(solc)
    settlement.tree_clock.check_tree(solc)
    settlement.cohort_clock.check_transition_clauses(solc)
    first.check_sources(solc)
    birth.check_birth_sources(solc)
    comparison.check_public(solc)
    check_writers(source, solc)

    with TemporaryDirectory(prefix='inv10-receiver-history-') as tmp:
        work = Path(tmp)
        generated = work / 'Inv10Source.lean'
        generated.write_text(constants)
        local = HERE / 'ReceiverHistory.lean'
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        for proof in [generated, *proofs, local]:
            target = work / proof.name
            if target != proof:
                shutil.copyfile(proof, target)
            output = source.run([lean, '-DwarningAsError=true', '-o', f'{proof.stem}.olean', proof.name],
                                work, env=env, text=True)
            if proof == local:
                audit(source, proof, output)
                print(output, end='')
    print('INV-10 receiver writer source bindings and strict Lean replay passed')


if __name__ == '__main__':
    main()
