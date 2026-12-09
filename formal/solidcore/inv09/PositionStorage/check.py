#!/usr/bin/env python3
"""Bind and rebuild the INV-09 position storage projection without cached proofs."""

import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
sys.dont_write_bytecode = True


def load(directory):
    spec = importlib.util.spec_from_file_location(directory, HERE.parent / directory / 'check.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def layout_source(projection, base):
    name = 'SecurityPoolCommitmentIndex'
    layout = projection.contracts[f'{base}{name}.sol'][name]['storageLayout']
    types = layout['types']
    lines = ['namespace Inv09.PositionStorage.Layout']
    for mapping, fields in (
        ('positions', [('binding', 'node', 1, 0, 'uint256'),
                       ('ownerBatch', 'owner', 0, 0, 'address'),
                       ('ownerBatch', 'batch', 0, 20, 'uint96'),
                       ('claimHealth', 'retiredRepClaimed', 2, 0, 'bool'),
                       ('claimHealth', 'healthyMutationEpoch', 2, 1, 'uint64')]),
        ('nodes', [('parent', 'parent', 0, 0, 'uint256'),
                   ('left', 'left', 1, 0, 'uint256'),
                   ('right', 'right', 2, 0, 'uint256'),
                   ('rep', 'rep', 3, 0, 'uint256'),
                   ('commitment', 'commitment', 4, 0, 'uint256'),
                   ('fees', 'ethFees', 5, 0, 'uint128'),
                   ('price', 'price', 6, 0, 'uint256'),
                   ('maxPrice', 'maximumPrice', 7, 0, 'uint256'),
                   ('packed', 'positionId', 8, 0, 'uint96'),
                   ('packed', 'retired', 8, 14, 'bool'),
                   ('packed', 'healthEpoch', 8, 15, 'uint64'),
                   ('retained', 'retainedCommitment', 9, 0, 'uint256')]),
    ):
        root, = (field for field in layout['storage'] if field['label'] == mapping)
        mapping_type = types[root['type']]
        key_type = 'uint96' if mapping == 'positions' else 'uint256'
        if mapping_type['encoding'] != 'mapping' or types[mapping_type['key']]['label'] != key_type:
            raise SystemExit(f'Unexpected mapping type: {mapping_type}')
        lines.append(f'def {mapping}Slot : Nat := {root["slot"]}')
        members = {member['label']: member for member in types[mapping_type['value']]['members']}
        offsets = {}
        for lean_name, label, slot, offset, solidity_type in fields:
            member = members[label]
            observed = (int(member['slot']), member['offset'], types[member['type']]['label'])
            if observed != (slot, offset, solidity_type):
                raise SystemExit(f'Unexpected layout for {mapping}.{label}: {observed}')
            offsets[lean_name] = slot
        lines.extend(f'def {field} : Nat := {slot}' for field, slot in offsets.items())
    return '\n'.join([*lines, 'end Inv09.PositionStorage.Layout', ''])


def audit_projection(projection):
    def statements(name):
        return projection.body('CommitmentIndex', name)['statements']

    for statement, expected in zip(statements('_create')[2:7], (
        'id = ++lastPositionId',
        'uint256 node = ++lastNode',
        'nodes[node] = Node({parent: 0, left: 0, right: 0, rep: rep, commitment: commitment, '
        'ethFees: 0, price: price, maximumPrice: price, positionId: id, height: 0, retired: false, '
        'healthEpoch: 0, retainedCommitment: remainingCommitment})',
        'positions[id] = Position({owner: owner, batch: batch, node: node, '
        'retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch})',
        '_insert(batch, node)',
    ), strict=True):
        projection.check(statement, expected)

    projection.check(statements('retire')[-1]['falseBody'], """
        { leaf.commitment = leaf.retainedCommitment;
          _reinsert(position);
          result.boundaryPositionId = id; }
    """)
    account = statements('accountOf')
    projection.check(account[0], 'Position storage position = positions[id]')
    projection.check(account[1], 'if (position.node == 0) return account')
    projection.check(account[2], 'Node storage leaf = nodes[position.node]')
    projection.check(account[-3], '(bool retired, uint256 ethFees) = _preview(position.node)')
    projection.check(account[-1]['falseBody'],
                     '{ account.rep = leaf.rep; account.commitment = leaf.commitment; }')
    projection.check(projection.body('CapitalLedger', '_replace'), """
        { uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, securityMultiplierBps());
          commitmentIndex.replace(id, rep, commitment, maxPrice);
          if (commitment == 0 || (isPriceValid() && maxPrice >= liquidationPrice))
              commitmentIndex.clearLiquidation(id); }
    """)
    print('Checked allocation order, partial retirement and live repricing operands')



def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    frame = load('ServiceFrame')
    base = frame.inv09
    if b'Version: 0.8.39+' not in base.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in base.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    frame.BASELINE = BASELINE
    current_source, service_source = frame.bind(solc)
    projection = base.Projection(*base.production(solc))
    service = load('Service')
    load('WriterHistory').audit_writes(projection, service.walk)
    load('Catalogue').audit_entrypoints(projection, service.walk)
    audit_projection(projection)
    layout = layout_source(projection, base.BASE)
    # The full source pin covers the writer bodies, including _create,
    # accountOf, the ordered service suffix and its metadata-only cleanup.
    with TemporaryDirectory(prefix='inv09-position-storage-') as scratch:
        build = Path(scratch)
        env = dict(os.environ, LEAN_PATH=str(build))

        def check(module, output=True):
            flags = ['-o', str(build / module.with_suffix('.olean').name)] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        def generate(name, content):
            path = build / f'{name}.lean'
            path.write_text(content)
            check(path)

        check(HERE.parent / 'Word.lean')
        generate('CurrentSource', current_source)
        for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
            check(HERE.parent / f'{name}.lean')
        generate('ServiceSource', service_source)
        for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                     'ServiceFrame/ServiceFrame', 'Catalogue/Catalogue'):
            check(HERE.parent / f'{name}.lean')
        generate('PositionLayout', layout)
        check(HERE / 'PositionStorage.lean')
        check(HERE / 'Audit.lean', output=False)


if __name__ == '__main__':
    main()
