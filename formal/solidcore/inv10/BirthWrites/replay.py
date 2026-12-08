"""Replay the source-bound INV-10 birth writes with pinned native compilers."""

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

HERE = Path(__file__).resolve().parent
BASELINE = 'fb35e95b589a5243e052135d9f5f2b228556de3f'
sys.dont_write_bytecode = True


def pinned(path):
    relative = path.relative_to(REPO).as_posix()
    expected = source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}'], REPO)
    source.require(PR3.matches(relative, expected, path.read_bytes()), f'Baseline drift: {relative}')


def check_birth_sources(solc):
    names = (source.INDEX, source.LEDGER, source.LIFECYCLE)
    paths = [f'{source.BASE}{name}.sol' for name in names]
    request = {
        'language': 'Solidity',
        'sources': {path: {'urls': [path]} for path in paths},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'],
                                   REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    source.require(not errors, '\n'.join(errors))
    entries = output['sources']
    for path in entries:
        pinned(REPO / 'solidity' / path)

    def check(contract, member, *clauses, free=False):
        path = f'{source.BASE}{contract}.sol'
        entry = entries[path]
        data = (REPO / 'solidity' / path).read_bytes()
        ast = entry['ast']['nodes']
        scope = ast if free else next(node['nodes'] for node in ast
                    if node.get('contractKind') in ('contract', 'abstract') and node['name'] == contract)
        function, = (node for node in scope
                     if node['nodeType'] == 'FunctionDefinition' and node['name'] == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        source.require(file_id == entry['id'], f'Unexpected AST source: {contract}.{member}')
        tail = ' '.join(data[start:start + size].decode().split())
        for clause in clauses:
            _, found, tail = tail.partition(clause)
            source.require(found, f'{contract}.{member}: missing ordered clause {clause}')

    index, ledger, delegate = names
    state, tree = 'SecurityPoolCapitalState', 'SecurityPoolCommitmentTree'
    check(state, '_capitalOwner',
          'return msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender;')
    check(state, '_settleOwner', 'Owner storage account = owners[owner].account;',
          'uint96 id = account.positionId;', 'if (id == 0) return;', 'commitmentIndex.claim(id);',
          'account.freeAttoRep += rep;', 'if (commitment == 0) account.positionId = 0;')
    check(ledger, '_setCommitment', '_settleOwner(_capitalOwner());',
          'id = owners[_capitalOwner()].account.positionId;',
          'commitmentIndex.accountOf(id);',
          'lifecycleDelegate.authorize, (commitment, reportId, useReport, position.rep, position.commitment)')
    check(ledger, 'executeReportOperation', 'reportOwner = sponsor;', 'address(this).call(data);',
          'reportOwner = address(0);')
    check(index, 'accountOf', 'Position storage position = positions[id];',
          'if (position.node == 0) return account;')
    check(index, 'repBackedAmount',
          'Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor)',
          free=True)
    check(index, 'maximumHealthyPriceOf', 'if (commitment == 0) return type(uint256).max;',
          'return repBackedAmount(rep, multiplier, commitment);', free=True)
    check(delegate, 'authorize', 'id = owner.positionId;',
          'uint256 rep = owner.freeAttoRep + oldRep;', 'owner.freeAttoRep = 0;',
          'if (id == 0) { id = commitmentIndex.create(_capitalOwner(), rep, commitment, maxPrice);',
          'owner.positionId = id;')
    check(index, '_create', 'require(owner != address(0) && commitment != 0,',
          'require(lastPositionId != type(uint96).max,', 'id = ++lastPositionId;',
          'uint256 node = ++lastNode;',
          'nodes[node] = Node({parent: 0, left: 0, right: 0, rep: rep, commitment: commitment, ethFees: 0, price: price, maximumPrice: price, positionId: id, height: 0, retired: false, healthEpoch: 0, retainedCommitment: remainingCommitment});',
          'positions[id] = Position({owner: owner, batch: batch, node: node, retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch});',
          '_insert(batch, node);')
    check(delegate, 'takeOver', 'address receiverOwner = _capitalOwner();',
          'commitmentIndex.takeover(id, repairAuctionCohort.positionId, receiverOwner,',
          'if (repaired == 0) return 0;', '_settleOwner(receiverOwner);',
          'receiverId = receiver.positionId;', 'if (receiverId != 0) { existing = commitmentIndex.accountOf(receiverId);',
          'receivedPrincipalAttoRep: receiverFreePrincipalAttoRep + takeoverReward',
          '_transferTakeoverPosition(id, commitment, debit, receiver, existing, plan, receiverOwner,')
    check(index, 'split', '_touch(id);', 'Position storage source = positions[id];',
          'Node storage leaf = nodes[source.node];', 'uint96 batch = source.batch;',
          '_detach(source.batch, source.node);', 'leaf.rep -= rep;', 'leaf.commitment -= commitment;',
          'leaf.price = remainingMaxPrice;', '_transferRemaining(leaf, leaf.commitment);',
          'if (remaining < minimumCommitment) remaining = 0;', '_reinsert(source);',
          '_create(receiver, batch, rep, commitment, receiverMaxPrice, remaining, 0);')
    check(index, '_transferRemaining', 'if (source.retainedCommitment > commitment) {',
          'transferred = source.retainedCommitment - commitment;', 'source.retainedCommitment = commitment;')
    check(index, 'replace', '_touch(id);', 'Position storage position = positions[id];',
          'Node storage leaf = nodes[position.node];', '_detach(position.batch, position.node);',
          'leaf.rep = rep;', 'leaf.commitment = commitment;', 'leaf.price = maxHealthyPrice;',
          '_reinsert(position);')
    check(tree, '_insert', 'uint256 cursor = roots[batch];', 'roots[batch] = leafId;',
          'return;', 'uint256 branch = ++lastNode;', '_attach(batch, parent, cursor, branch);')
    check(tree, 'healthEpoch', 'uint256 cursor = positions[id].node;', 'while (cursor != 0) {',
          'if (epoch < node.healthEpoch) epoch = node.healthEpoch;', 'cursor = node.parent;')


# Exact dependencies of each local theorem, including any transitive axioms.
CLASSICAL = {'propext', 'Classical.choice', 'Quot.sound'}
AUDIT = {
    'BirthWrites.lean': {
        'insert_counter_ge': set(),
        'ordinary_birth': {'propext', 'Quot.sound'},
        # Lean 4.36 core: Lean.Grind.instIsPreorderNat (Init.GrindInstances.Ring.Nat) adds Quot.sound via
        # Lean.Omega.combo_sat'; same statement (4.28 {propext}). See README.
        'installation_unique': {'propext', 'Quot.sound'},
        'detach_read': {'propext'},
        'ordinary_first': CLASSICAL,
        'split_first': CLASSICAL,
    },
    'Fixtures.lean': {
        'leaf_endpoint': {'propext'},
        'settled_sponsor_birth': CLASSICAL,
        'distinct_receiver_in_captured_batch': CLASSICAL,
        'uncleared_receiver_keeps_nonzero_mutation': {'propext', 'Quot.sound'},
    },
}


def audit(path, output):
    expected = AUDIT[path.name]
    names = set(re.findall(r'^(?:private )?theorem (\w+)', path.read_text(), re.M))
    source.require(names == expected.keys(), f'{path.name}: audit manifest differs from theorem set')
    seen = set()
    for line in output.splitlines():
        match = re.fullmatch(rf"'(?:_private\.{path.stem}\.\d+\.)?Inv10\.BirthWrites\.(\w+)' "
                             r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        actual = set(axioms.split(', ')) if axioms else set()
        source.require(name not in seen and expected.get(name) == actual, f'Unexpected audit: {line}')
        seen.add(name)
    source.require(seen == names, f'{path.name}: missing audits {sorted(names - seen)}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True)
    parser.add_argument('--lean', required=True)
    args = parser.parse_args()
    solc, lean = (str(Path(shutil.which(binary) or binary).resolve()) for binary in (args.solc, args.lean))
    source.require('Version: 0.8.35+commit.47b9dedd.' in source.run([solc, '--version'], text=True),
                   'Expected native solc 0.8.35')
    lean_version = source.run([lean, '--version'], text=True)
    source.require(lean_version.startswith('Lean (version 4.36.0,')
                   and 'commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9' in lean_version,
                   'Expected Lean 4.36.0')
    source.BASELINE = first.cohort.tree_clock.claim.BASELINE = BASELINE
    dependencies = (*first.cohort.DEPENDENCIES, 'CohortClock/Suffix.lean', 'CohortClock/Trace.lean',
                    'FirstObservation/First.lean')
    for name in (*dependencies, *first.cohort.BINDINGS, 'CohortClock/replay.py',
                 'FirstObservation/replay.py'):
        pinned(HERE.parent / name)
    constants = source.source_projection(solc)
    first.cohort.tree_clock.check_tree(solc)
    first.cohort.check_transition_clauses(solc)
    first.BASELINE = BASELINE
    first.check_sources(solc)
    check_birth_sources(solc)
    with TemporaryDirectory(prefix='inv10-birth-writes-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        proofs = [*(HERE.parent / name for name in dependencies), HERE / 'BirthWrites.lean',
                  HERE / 'Fixtures.lean']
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
    print('INV-10 birth writes source bindings and strict Lean replay passed')


if __name__ == '__main__':
    REPO = HERE.parents[3]
    binding = HERE.parent / 'FirstObservation/replay.py'
    relative = binding.relative_to(REPO).as_posix()
    expected = subprocess.check_output(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}'], cwd=REPO)
    if not PR3.matches(relative, expected, binding.read_bytes()):
        raise SystemExit(f'Baseline drift: {relative}')
    spec = importlib.util.spec_from_file_location('first_observation', binding)
    first = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(first)
    source = first.source
    main()
