"""Pin INV-10 source evidence and replay the first-observation theorem roots."""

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
BASELINE = 'a0614805c393c3cedccde8d6ffb6ed222acf8eab'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('cohort_clock', HERE.parent / 'CohortClock/replay.py')
cohort = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cohort)
source = cohort.source


def check_sources(solc):
    ledger, index, lifecycle = source.LEDGER, source.INDEX, source.LIFECYCLE
    tree = 'SecurityPoolCommitmentTree'
    pool, fork = 'SecurityPool', 'SecurityPoolForkCoordinator'
    def compile_ast(contracts, **settings):
        paths = [f'{source.BASE}{name}.sol' for name in contracts]
        request = {
            'language': 'Solidity',
            'sources': {path: {'urls': [path]} for path in paths},
            'settings': {'outputSelection': {'*': {'': ['ast']}}, **settings},
        }
        output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'],
                                       source.REPO / 'solidity', input=json.dumps(request).encode()))
        errors = [item['formattedMessage'] for item in output.get('errors', [])
                  if item['severity'] == 'error']
        source.require(not errors, '\n'.join(errors))
        return output['sources']

    typed = compile_ast((ledger, index, lifecycle))
    parsed = compile_ast((pool, fork), stopAfter='parsing')
    contents = {}
    for path in typed.keys() | parsed.keys():
        relative = f'solidity/{path}'
        data = (source.REPO / relative).read_bytes()
        source.require(data == source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                       f'Compiler input drift: {relative}')
        contents[path] = data

    def check(contract, member, *clauses):
        path = f'{source.BASE}{contract}.sol'
        entry = (typed | parsed)[path]
        definition, = (node for node in entry['ast']['nodes']
                       if node.get('contractKind') in ('contract', 'abstract') and node['name'] == contract)
        function, = (node for node in definition['nodes']
                     if node['nodeType'] in ('FunctionDefinition', 'ModifierDefinition')
                     and node['name'] == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        source.require(file_id == entry['id'], f'Unexpected AST source for {member}')
        tail = ' '.join(contents[path][start:start + size].decode().split())
        for clause in clauses:
            _, found, tail = tail.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')

    check(ledger, 'setCommitment', '_setCommitment(commitment, 0, USE_ACCEPTED_PRICE)')
    check(ledger, 'setCommitmentWithReport', '_setCommitment(commitment, reportId, USE_FUNDED_REPORT)')
    check(ledger, '_setCommitment', '_requireOpen();', '_checkpointAccounting();',
          '_settleOwner(_capitalOwner());', 'id = owners[_capitalOwner()].account.positionId;',
          'bool pending = position.batch != 0;', '_requireFresh();',
          'abi.encodeCall(lifecycleDelegate.authorize,',
          'if (isPriceValid()) current -= _cure(id, commitment, commitment == 0);',
          'if (current > commitment && !pending) commitmentIndex.requestRetirement(id, commitment, minimumCommitmentAttoEth);',
          '_serveRetirement(id);')
    check(lifecycle, 'authorize', 'Owner storage owner = owners[_capitalOwner()].account;',
          'id = owner.positionId;', 'uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, multiplier);',
          'if (id == 0) { id = commitmentIndex.create(_capitalOwner(), rep, commitment, maxPrice);',
          'owner.positionId = id;')
    check(index, 'create', '_create(owner, 0, rep, commitment, maxHealthyPrice, 0, 0)')
    check(index, 'takeover', 'require(positions[id].owner != receiver && leaf.price < price,')
    check(lifecycle, 'takeOver', 'address receiverOwner = _capitalOwner();', '_settleOwner(receiverOwner);',
          'Owner storage receiver = owners[receiverOwner].account;', '_transferTakeoverPosition(id,')
    check(lifecycle, '_transferTakeoverPosition',
          'uint256 maxPrice = maximumHealthyPriceOf(receiverPrincipalAttoRep, receiverCommitmentAttoEth, multiplier);',
          'receiverId = receiver.positionId;',
          'if (receiverId == 0) { receiverId = commitmentIndex.split(id, receiverOwner, debit, commitment, plan.remainingMaxPrice, maxPrice, minimumCommitmentAttoEth);',
          'receiver.positionId = receiverId;',
          '_replaceAndClear(receiverId, receiverPrincipalAttoRep, receiverCommitmentAttoEth, maxPrice);')
    check(lifecycle, '_replaceAndClear', 'commitmentIndex.replace(id, rep, commitment, maxPrice);',
          'if (maxPrice >= liquidationPrice) commitmentIndex.clearLiquidation(id);')
    check(index, 'clearLiquidation', 'positions[id].healthyMutationEpoch = healthObservationEpoch;')
    check(index, 'split', 'uint96 batch = source.batch;', '_detach(source.batch, source.node);',
          '_reinsert(source);',
          'receiverId = _create(receiver, batch, rep, commitment, receiverMaxPrice, remaining, 0);')
    check(index, '_reinsert', 'if (leaf.retainedCommitment != 0 && leaf.commitment <= leaf.retainedCommitment)',
          'position.batch = 0;', 'if (leaf.commitment != 0) _insert(position.batch, position.node);')
    check(index, 'requestRetirement', '_touch(id);', 'Position storage position = positions[id];',
          'Node storage leaf = nodes[position.node];', 'require(position.batch == 0 && leaf.commitment != 0,',
          'require(remainingCommitment < leaf.commitment,',
          'require(remainingCommitment == 0 || (remainingCommitment >= minimumCommitment && leaf.commitment - remainingCommitment >= minimumCommitment),',
          '_detach(0, position.node);', 'position.batch = nextBatch;', '_assignRetirementOrder(id);',
          'leaf.retainedCommitment = remainingCommitment;', '_insert(nextBatch, position.node);',
          '_syncReservation(id, leaf.commitment - remainingCommitment);')
    check(index, '_assignRetirementOrder', 'retirementOrder[id] = ++lastRetirementOrder;')
    check(index, '_syncReservation', 'reservedReduction[id] = amount;',
          'retirementSums[cursor] += amount - old;', 'retirementSums[cursor] -= old - amount;')
    check(tree, '_detach', 'roots[batch] = 0;', '_attach(batch, grandparent, parent, sibling);',
          'nodes[leafId].parent = 0;', '_repair(batch, grandparent);')
    check(tree, '_insert', 'uint256 cursor = roots[batch];', 'roots[batch] = leafId;',
          '_push(cursor);', '_attach(batch, parent, cursor, branch);', '_repair(batch, parent);')
    check(index, 'observeHealthy', 'uint64 epoch = ++healthObservationEpoch;',
          'observationTimes[epoch] = uint48(block.timestamp);', 'observedPrice = price;',
          '_observeHealthy(roots[0], price, epoch);', '_observeHealthy(_currentRoot(), price, epoch);',
          '_observeHealthy(roots[nextBatch], price, epoch);')
    check(index, '_promote', 'if (_currentRoot() != 0) return;', 'currentBatch = 0;',
          'if (roots[nextBatch] == 0) return;', 'currentBatch = nextBatch;', '++nextBatch;')
    check(index, 'initialize', 'nextBatch = 1;')
    check(index, 'initCohorts', 'require(nextBatch == 1 && lastPositionId == 0,',
          'currentBatch = currentId;', 'nextBatch = nextId;', 'importsOpen = true;')
    check(index, 'operational', 'require(!importsOpen,')
    check(index, '_currentRoot', 'return currentBatch == 0 ? 0 : roots[currentBatch];')
    check(index, 'importPosition', 'require(importsOpen,',
          'require(batch == 0 || batch == currentBatch || batch == nextBatch,',
          '_create(owner, batch, rep, commitment, maxHealthyPrice, remainingCommitment, order)')
    check(lifecycle, 'beginForkImport', 'importing = true;', 'commitmentIndex.initCohorts(1, 2);')
    check(lifecycle, 'importChoice', 'require(importing &&',
          'Owner storage account = owners[owner].account;', 'require(account.positionId == 0 &&',
          'commitmentIndex.importPosition(owner, position.rep, position.commitment, maximumHealthyPriceOf(position.rep, position.commitment, ICapitalHost(address(this)).securityMultiplierBps()), position.batch, position.remainingCommitment, position.retirementOrder);',
          'account.positionId = id;')
    for member, arguments in (('beginForkImport', ''), ('importChoice', 'owner, position, target'),
                              ('finishForkImport', 'fundedDemand')):
        check(ledger, member, f'abi.encodeCall(lifecycleDelegate.{member}, ({arguments}))')
    check(fork, 'choose', 'securityPool.capitalLedger(child).importChoice(msg.sender, position, target);')
    check(fork, '_finalize', 'securityPool.capitalLedger(child).finishForkImport(branch.parentCash + raisedAttoEth);',
          'securityPool.activateForkChild(child);')
    check(index, 'sealImports', 'require(importsOpen,', 'importsOpen = false;')
    check(pool, 'prepareForkChild', '_createCapital(child).beginForkImport();')
    check(pool, 'onSharedPriceAccepted', 'require(msg.sender == factory.sharedPriceFeeds(address(this), universeId),',
          'capitalLedger[universeId].acceptPrice(price, validUntil);')
    check(ledger, 'acceptPrice', 'require(msg.sender == securityPool,', '_checkpointAccounting();',
          'abi.encodeCall(lifecycleDelegate.acceptPrice, (feed, price, validUntil))')
    check(index, '_distressObservation',
          'if (cursor == 0 || leaf.commitment == 0 || leaf.retired || leaf.price >= observedPrice) return 0;',
          'Math.max(healthEpoch(id), positions[id].healthyMutationEpoch)',
          'if (epoch == healthObservationEpoch) return 0;', 'return epoch + 1;')
    catalogue = (source.REPO / source.CATALOGUE).read_text()
    source.require('Ordinary new owners and imported positions have their own first applicable observation.'
                   in catalogue.split('id="inv-10"', 1)[1].split('</details>', 1)[0],
                   'Literal INV-10 clause drift')



ROOTS = {
    'First.lean': {'ordinary_creation', 'ordinary_split', 'imported_position', 'fresh_seal_first',
                   'expired_seal_first', 'observed_root', 'distinct_owner', 'distinct_leaf_at_birth',
                   'retirement_move', 'replay_position_rows', 'first_observation_readback'},
    'Examples.lean': {'creation_requests_retirement', 'retiring_takeover_receiver',
                      'fresh_import_endpoint', 'expired_import_endpoint', 'import_deadline_endpoints'},
}


def audit(path, output):
    names = set(re.findall(r'^(?:private )?theorem (\w+)', path.read_text(), re.M))
    missing = ROOTS[path.name] - names
    source.require(not missing, f'Missing theorem roots: {sorted(missing)}')
    private_prefix = rf"(?:_private\.{re.escape(path.stem)}\.\d+\.)?"
    # Lean 4.36 wraps a long axiom list over lines (`[propext,\n Classical.choice,\n Quot.sound]`); rejoin it.
    output = re.sub(r',\n\s+', ', ', output)
    for line in output.splitlines():
        match = re.fullmatch(rf"'{private_prefix}Inv10\.FirstObservation\.(\w+)' "
                             r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line)
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        source.require(name in names and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        names.remove(name)
    source.require(not names, f'{path.name}: missing axiom reports {sorted(names)}')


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
    source.BASELINE = cohort.tree_clock.claim.BASELINE = BASELINE
    dependencies = (*cohort.DEPENDENCIES, 'CohortClock/Suffix.lean', 'CohortClock/Trace.lean')
    for name in (*dependencies, *cohort.BINDINGS, 'CohortClock/replay.py'):
        path = HERE.parent / name
        relative = path.relative_to(source.REPO).as_posix()
        source.require(PR3.matches(relative, source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                                   path.read_bytes()),
                       f'Proof dependency drift: {relative}')
    constants = source.source_projection(solc)
    cohort.tree_clock.check_tree(solc)
    cohort.check_transition_clauses(solc)
    check_sources(solc)
    with TemporaryDirectory(prefix='inv10-first-observation-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        proofs = [*(HERE.parent / name for name in dependencies), HERE / 'First.lean', HERE / 'Examples.lean']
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
    print('INV-10 first-observation source bindings and strict Lean replay passed')


if __name__ == '__main__':
    main()
