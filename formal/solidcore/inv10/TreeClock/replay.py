"""Check the pinned INV-10 tree clock source bindings and Lean proofs."""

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
BASELINE = 'df6eec285c595010382aa7bed1ec0fae2342bc06'
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('claim', HERE.parent / 'CommittedClaim/replay.py')
claim = importlib.util.module_from_spec(spec)
spec.loader.exec_module(claim)
source = claim.source


def check_tree(solc):
    contracts = (source.TREE, source.INDEX)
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
                       if node.get('name') == contract and node['nodeType'] == 'ContractDefinition')
        function, = (node for node in definition['nodes'] if node.get('name') == member)
        start, size, file_id = map(int, function['body']['src'].split(':'))
        source.require(file_id == entry['id'], f'Unexpected AST source for {member}')
        raw = (source.REPO / 'solidity' / path).read_bytes()
        body = ' '.join(raw[start:start + size].decode().split())
        for clause in clauses:
            _, found, body = body.partition(clause)
            source.require(found, f'{contract}.{member} missing ordered source clause: {clause}')

    tree = source.TREE
    check(tree, '_before', 'a.price < b.price || (a.price == b.price && a.positionId < b.positionId)')
    check(tree, '_refresh', 'node.price = left.price;', 'node.maximumPrice = right.maximumPrice;',
          'node.positionId = left.positionId;', 'Math.max(left.height, right.height) + 1')
    check(tree, '_branch', 'node.left = left;', 'node.right = right;',
          'nodes[left].parent = id;', 'nodes[right].parent = id;', '_refresh(id);')
    check(tree, '_insert', 'uint256 cursor = roots[batch];', 'if (cursor == 0)',
          'roots[batch] = leafId;', 'leaf.parent = 0;', '_push(cursor);',
          'cursor = _before(leaf, nodes[nodes[cursor].right]) ? nodes[cursor].left : nodes[cursor].right;',
          'uint256 branch = ++lastNode;', '_branch(branch, leafId, cursor);',
          '_branch(branch, cursor, leafId);', '_attach(batch, parent, cursor, branch);',
          '_repair(batch, parent);')
    check(tree, '_attach', 'nodes[newChild].parent = parent;', 'roots[batch] = newChild;',
          'nodes[parent].left = newChild;', 'nodes[parent].right = newChild;')
    check(tree, '_detach', 'uint256 parent = nodes[leafId].parent;', 'roots[batch] = 0;',
          'nodes[parent].left == leafId ? nodes[parent].right : nodes[parent].left;',
          'uint256 grandparent = nodes[parent].parent;', '_attach(batch, grandparent, parent, sibling);',
          'nodes[leafId].parent = 0;', '_repair(batch, grandparent);')
    check(tree, '_repair', 'uint256 parent = nodes[cursor].parent;', '_refresh(cursor);',
          '_balance(cursor);', '_attach(batch, parent, cursor, replacement);', 'cursor = parent;')
    check(tree, '_balance', 'nodes[node.left].height > nodes[node.right].height + 1',
          'nodes[nodes[left].right].height > nodes[nodes[left].left].height',
          'node.left = _rotateLeft(left);', 'return _rotateRight(id);',
          'nodes[node.right].height > nodes[node.left].height + 1',
          'nodes[nodes[right].left].height > nodes[nodes[right].right].height',
          'node.right = _rotateRight(right);', 'return _rotateLeft(id);')
    for side, opposite in (('left', 'right'), ('right', 'left')):
        check(tree, f'_rotate{opposite.title()}', '_push(id);', f'replacement = nodes[id].{side};',
              '_push(replacement);', f'uint256 middle = nodes[replacement].{opposite};',
              'nodes[replacement].parent = nodes[id].parent;', f'nodes[id].{side} = middle;',
              'nodes[middle].parent = id;', f'nodes[replacement].{opposite} = id;',
              'nodes[id].parent = replacement;', '_refresh(id);', '_refresh(replacement);')
    check(source.INDEX, 'moveRepairAuctionShare', '_touch(id);', '_detach(0, source.node);',
          'from.rep -= rep;', 'from.commitment -= commitment;', '_reinsert(source);',
          '_touch(receiverId);', '_detach(receiver.batch, receiver.node);', 'to.price = receiverMaxPrice;',
          '_reinsert(receiver);', 'nodes[positions[receiverId].node].healthEpoch = observed;',
          'positions[receiverId].healthyMutationEpoch = mutation;')
    check(source.INDEX, '_reinsert', 'position.batch = 0;',
          'if (leaf.commitment != 0) _insert(position.batch, position.node);')
    check(source.INDEX, 'observeHealthy', '++healthObservationEpoch;',
          'observationTimes[epoch] = uint48(block.timestamp);', 'observedPrice = price;',
          '_observeHealthy(roots[0], price, epoch);', '_observeHealthy(_currentRoot(), price, epoch);',
          '_observeHealthy(roots[nextBatch], price, epoch);')
    check(tree, '_observeHealthy', 'if (node.price >= price)', 'node.healthEpoch = epoch;',
          'if (node.maximumPrice < price) return;', 'if (nodes[node.right].price < price)',
          'nodes[node.right].healthEpoch = epoch;', 'cursor = node.left;')


def audit(path, output):
    # All named theorem declarations in the new files, including private ones,
    # must have a successful report. The dependency files are pinned above.
    code = path.read_text()
    expected = set(re.findall(r'^#print axioms (\w+)$', code, re.M))
    if path.parent == HERE:
        names = set(re.findall(r'^(?:@\[simp\] )?(?:private )?theorem (\w+)', code, re.M))
        source.require(names == expected, f'{path.name}: incomplete local axiom requests')
    for line in output.splitlines():
        match = re.fullmatch(
            r"'Inv10(?:\.(?:TreeClock|CommittedClaim|Comparison))?\.([^']+)' "
            r"(?:depends on axioms: \[(.*)\]|does not depend on any axioms)", line,
        )
        source.require(match is not None, f'Unexpected Lean output: {line}')
        name, axioms = match.groups()
        source.require(name in expected and (not axioms or set(axioms.split(', ')) <= {
            'propext', 'Classical.choice', 'Quot.sound',
        }), f'Unexpected axiom report: {line}')
        expected.remove(name)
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
    source.BASELINE = claim.BASELINE = BASELINE
    dependencies = [HERE.parent / name for name in (
        'Inv10.lean', 'Comparison/Inv10Comparison.lean', 'CommittedClaim/Inv10CommittedClaim.lean',
        'replay.py', 'Comparison/replay.py', 'CommittedClaim/replay.py',
    )]
    for path in dependencies:
        relative = path.relative_to(source.REPO).as_posix()
        source.require(PR3.matches(relative, source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{relative}']),
                                   path.read_bytes()),
                       f'Proof dependency drift: {relative}')
    constants = source.source_projection(solc)
    claim.comparison.check_activation(solc)
    claim.check_claim(solc)
    check_tree(solc)
    with TemporaryDirectory(prefix='inv10-tree-clock-') as tmp:
        work = Path(tmp)
        (work / 'Inv10Source.lean').write_text(constants)
        proofs = [*dependencies[:3], HERE / 'Tree.lean', HERE / 'Claim.lean', HERE / 'History.lean', HERE / 'Examples.lean']
        env = dict(os.environ, LEAN_PATH=tmp)
        env.pop('LEAN_SRC_PATH', None)
        command = [lean, '-DwarningAsError=true']
        for path in [work / 'Inv10Source.lean', *proofs]:
            target = work / path.name
            if target != path:
                shutil.copyfile(path, target)
            proof = source.run([*command, '-o', f'{path.stem}.olean', path.name], work, env=env, text=True)
            audit(path, proof)
            print(proof, end='')
    print('INV-10 tree clock source bindings and strict Lean replay passed')


if __name__ == '__main__':
    main()
