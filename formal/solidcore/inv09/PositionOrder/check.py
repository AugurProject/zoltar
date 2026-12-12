#!/usr/bin/env python3
"""Rebuild and audit the source-bound INV-09 position-order proof."""

import argparse
from hashlib import sha256
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
sys.dont_write_bytecode = True


def load(path):
    spec = importlib.util.spec_from_file_location(path.parent.name + '_check', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def bind_layout(base, projection):
    index = 'SecurityPoolCommitmentIndex'
    layout = projection.contracts[f'{base.BASE}{index}.sol'][index]['storageLayout']
    types = layout['types']
    fields = {field['label']: field for field in layout['storage']}

    def field_shape(field):
        return (int(field['slot']), field['offset'], types[field['type']]['label'])

    def mapping(name, slot, key, value):
        field = fields[name]
        entry = types[field['type']]
        if (int(field['slot']), field['offset'], entry['encoding'],
                types[entry['key']]['label'], types[entry['value']]['label']) != (
                    slot, 0, 'mapping', key, value):
            raise SystemExit(f'Unexpected mapping layout for {name}')
        return {member['label']: field_shape(member)
                for member in types[entry['value']].get('members', [])}

    nodes = mapping('nodes', 1, 'uint256', 'struct SecurityPoolCommitmentTree.Node')
    positions = mapping('positions', 2, 'uint96', 'struct SecurityPoolCommitmentTree.Position')
    mapping('roots', 3, 'uint96', 'uint256')
    expected = {
        'parent': (0, 0, 'uint256'), 'left': (1, 0, 'uint256'), 'right': (2, 0, 'uint256'),
        'price': (6, 0, 'uint256'), 'positionId': (8, 0, 'uint96'),
    }
    for name, shape in expected.items():
        if nodes[name] != shape:
            raise SystemExit(f'Unexpected Node.{name} layout: {nodes[name]}')
    if positions['node'] != (1, 0, 'uint256'):
        raise SystemExit(f'Unexpected Position.node layout: {positions["node"]}')
    slot, byte, kind = nodes['positionId']
    return (
        'namespace Inv09.PositionOrder\n'
        f'def parentOffset : Nat := {nodes["parent"][0]}\n'
        f'def positionIdOffset : Nat := {slot}\n'
        f'def positionIdBitOffset : Nat := {byte * 8}\n'
        f'def positionIdBits : Nat := {kind.removeprefix("uint")}\n'
        'def before (aPrice bPrice aId bId : Nat) : Prop :=\n'
        '  aPrice < bPrice ∨ (aPrice = bPrice ∧ aId < bId)\n'
        'instance (aPrice bPrice aId bId : Nat) : Decidable (before aPrice bPrice aId bId) :=\n'
        '  inferInstanceAs (Decidable (_ ∨ (_ ∧ _)))\n'
        'end Inv09.PositionOrder\n'
    )


def audit_topology(base, projection, walk, root_target):
    tree = 'SecurityPoolCommitmentTree'
    expected = {
        'left': {'_branch', '_attach', '_balance', '_rotateLeft', '_rotateRight'},
        'right': {'_branch', '_attach', '_balance', '_rotateLeft', '_rotateRight'},
        'parent': {'_branch', '_attach', '_detach', '_insert', '_rotateLeft', '_rotateRight'},
        'roots': {'_attach', '_detach', '_insert'},
        'lastNode': {'_insert', '_create'},
    }
    declarations = projection.sources[f'{base.BASE}{tree}.sol']['ast']['nodes']
    contract, = (node for node in declarations if node.get('name') == tree)
    struct, = (node for node in contract['nodes']
               if node['nodeType'] == 'StructDefinition' and node['name'] == 'Node')
    ids = {node['id']: node['name'] for node in contract['nodes'] + struct['members']
           if node['nodeType'] == 'VariableDeclaration' and node['name'] in expected}
    actual = {field: set() for field in expected}
    for source in projection.sources.values():
        for function in walk(source['ast']):
            if function['nodeType'] != 'FunctionDefinition':
                continue
            for node in walk(function.get('body')):
                if node['nodeType'] == 'Assignment':
                    target = node['leftHandSide']
                elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                    target = node['subExpression']
                else:
                    continue
                parts = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
                for part in parts:
                    field = ids.get(root_target(part)) if part is not None else None
                    if field is not None:
                        actual[field].add(function['name'])
    if actual != expected:
        raise SystemExit(f'Unexpected topology writers: {actual}')
    print('Checked root, child, parent and allocation writer census')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    frame = load(HERE.parent / 'ServiceFrame' / 'check.py')
    base = frame.inv09
    if b'Version: 0.8.39+' not in base.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in base.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    base.BASELINE = BASELINE
    projection = base.Projection(*base.production(solc))
    base_source = projection.generate()

    mutation = load(HERE.parent / 'Mutation' / 'check.py')
    rows = [
        f'{sha256(projection.source(projection.body(contract, name)).encode()).hexdigest()}  '
        f'{contract}.{name}'
        for contract, names in mutation.FUNCTIONS.items() for name in names
    ]
    if rows != (mutation.HERE / 'source-bodies.sha256').read_text().splitlines():
        raise SystemExit('Published mutation writer bodies differ')
    print(f'Checked {len(rows)} mutation bodies against the source binding')

    service = load(HERE.parent / 'Service' / 'check.py')
    writer = load(HERE.parent / 'WriterHistory' / 'check.py')
    writer.audit_writes(projection, service.walk)
    audit_topology(base, projection, service.walk, writer.root_target)
    for name in ('SecurityPool', 'SecurityPoolBoundClones', 'CreationCodeStorage'):
        base.pinned(f'solidity/{base.BASE}{name}.sol')

    for name, expected in {
        'initialize': 'nextBatch = 1;',
        '_create': (
            'id = ++lastPositionId;',
            'uint256 node = ++lastNode;',
            'nodes[node] = Node({parent: 0, left: 0, right: 0, rep: rep, commitment: commitment, '
            'ethFees: 0, price: price, maximumPrice: price, positionId: id, height: 0, '
            'retired: false, healthEpoch: 0, retainedCommitment: remainingCommitment});',
            'positions[id] = Position({owner: owner, batch: batch, node: node, '
            'retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch});',
            '_insert(batch, node);',
        ),
    }.items():
        statements = projection.body('CommitmentIndex', name)['statements']
        if isinstance(expected, str):
            projection.check(statements[-1], expected)
        else:
            for stmt, source in zip(statements[2:7], expected, strict=True):
                projection.check(stmt, source)

    projection.check(projection.body('CommitmentTree', '_before'),
        '{ return a.price < b.price || (a.price == b.price && a.positionId < b.positionId); }')
    position_source = bind_layout(base, projection)
    service_source = service.audit(projection)

    with TemporaryDirectory(prefix='inv09-position-order-') as scratch:
        build = Path(scratch)
        env = dict(os.environ, LEAN_PATH=str(build))

        def check(module, output=True):
            flags = ['-o', build / module.with_suffix('.olean').name] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        def generate(name, content):
            path = build / name
            path.write_text(content)
            return path

        check(HERE.parent / 'Word.lean')
        check(generate('CurrentSource.lean', base_source))
        for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
            check(HERE.parent / f'{name}.lean')
        check(generate('ServiceSource.lean', service_source))
        for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                     'ServiceFrame/ServiceFrame', 'Catalogue/Catalogue'):
            check(HERE.parent / f'{name}.lean')
        check(generate('PositionOrderSource.lean', position_source))
        check(HERE / 'PositionOrder.lean')
        check(HERE / 'Audit.lean', output=False)


if __name__ == '__main__':
    main()
