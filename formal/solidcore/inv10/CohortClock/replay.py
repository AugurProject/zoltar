"""Type-check the pinned Solidity bindings and replay the INV-10 cohort clock."""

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
BASELINE = '4480a61e2259abe1877a7ac5f9a4492dab07d324'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('tree_clock', HERE.parent / 'TreeClock/replay.py')
tree_clock = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tree_clock)
source = tree_clock.source

DEPENDENCIES = (
    'Inv10.lean',
    'Comparison/Inv10Comparison.lean',
    'CommittedClaim/Inv10CommittedClaim.lean',
    'TreeClock/Tree.lean',
    'TreeClock/Claim.lean',
    'TreeClock/History.lean',
)
BINDINGS = ('replay.py', 'Comparison/replay.py', 'CommittedClaim/replay.py', 'TreeClock/replay.py')
MODULES = ('Suffix.lean', 'Trace.lean', 'ClaimHistory.lean', 'Examples.lean')


def check_transition_clauses(solc):
    contracts = (source.INDEX, source.TREE, source.LIFECYCLE)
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

    index = source.INDEX
    tree = source.TREE
    lifecycle = source.LIFECYCLE
    check(index, 'importPosition', 'require(importsOpen,', 'return _create(owner, batch,')
    check(index, '_create', 'id = ++lastPositionId;', 'uint256 node = ++lastNode;',
          'healthEpoch: 0,', 'healthyMutationEpoch: healthObservationEpoch',
          '_insert(batch, node);')
    check(lifecycle, 'finishForkImport', 'commitmentIndex.sealImports();', 'importing = false;',
          'if (isPriceValid()) commitmentIndex.observeHealthy(liquidationPrice);')
    check(lifecycle, 'acceptPrice', 'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);',
          'if (!importing && block.timestamp >= priceValidUntil) commitmentIndex.restartLiquidationClock();',
          'priceValidUntil = validUntil;', 'if (!importing) commitmentIndex.observeHealthy(liquidationPrice);')
    check(index, 'restartLiquidationClock', 'distressRestart = CheckedCast.toUint48(block.timestamp);')
    check(tree, '_observeHealthy', 'if (node.price >= price) { node.healthEpoch = epoch; return; }',
          'if (node.maximumPrice < price) return;',
          'if (nodes[node.right].price < price) cursor = node.right;',
          'else { nodes[node.right].healthEpoch = epoch; cursor = node.left; }')
    check(tree, 'healthEpoch', 'uint256 cursor = positions[id].node;',
          'if (epoch < node.healthEpoch) epoch = node.healthEpoch;', 'cursor = node.parent;')
    check(tree, '_touch', 'uint256 cursor = positions[id].node;',
          'cursor = nodes[cursor].parent;', 'path[depth++] = cursor;',
          'while (depth != 0) _push(path[--depth]);')
    check(tree, '_push', 'if (node.left == 0) return;',
          'if (left.healthEpoch < node.healthEpoch) left.healthEpoch = node.healthEpoch;',
          'if (right.healthEpoch < node.healthEpoch) right.healthEpoch = node.healthEpoch;',
          'node.healthEpoch = 0;')
    check(index, 'claim', '_touch(id);')
    check(index, 'replace', '_touch(id);', '_detach(position.batch, position.node);',
          'leaf.price = maxHealthyPrice;', '_reinsert(position);')
    check(index, 'split', '_touch(id);', '_detach(source.batch, source.node);',
          'leaf.price = remainingMaxPrice;', '_reinsert(source);', 'receiverId = _create(receiver, batch,')
    check(index, 'transferTo', '_touch(sourceId);', '_touch(receiverId);',
          '_detach(source.batch, source.node);', '_detach(receiver.batch, receiver.node);',
          'from.price = sourceMaxPrice;', 'to.price = receiverMaxPrice;',
          '_reinsert(source);', '_reinsert(receiver);')
    check(index, 'requestRetirement', '_touch(id);', '_detach(0, position.node);',
          'position.batch = nextBatch;', '_insert(nextBatch, position.node);')
    check(index, 'retire', '_touch(id);', '_promote();', '_detach(position.batch, position.node);',
          'leaf.retired = true;', '_reinsert(position);')
    check(index, 'moveRepairAuctionShare', '_touch(id);',
          'require(source.batch == 0 && !from.retired && from.commitment != 0,',
          '(from.healthEpoch, source.healthyMutationEpoch);', '_detach(0, source.node);',
          'from.rep -= rep;', 'from.commitment -= commitment;', '_reinsert(source);',
          '_create(owner, 0, rep, commitment, from.price, 0, 0);',
          'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;')
    check(index, '_distressObservation', 'leaf.price >= observedPrice) return 0;',
          'Math.max(healthEpoch(id), positions[id].healthyMutationEpoch)',
          'if (epoch == healthObservationEpoch) return 0;', 'return epoch + 1;')


def audit(path, output):
    names = set(re.findall(r'^(?:private )?theorem (\w+)', path.read_text(), re.M))
    for line in output.splitlines():
        match = re.fullmatch(
            r"'(?:_private\.\w+\.\d+\.)?Inv10\.TreeClock\.CohortClock\.(\w+)' "
            r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line,
        )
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
    check_transition_clauses(solc)

    with TemporaryDirectory(prefix='inv10-cohort-clock-') as tmp:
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
            else:
                tree_clock.audit(path, proof)
    print('INV-10 cohort clock source bindings and strict Lean replay passed')


if __name__ == '__main__':
    main()
