#!/usr/bin/env python3
"""Replay the source-bound INV-09 reservation history in a fresh Lean build."""

import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
INV = HERE.parent
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('ready_check', INV / 'ReadyRead/check.py')
ready = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ready)
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'


def pinned(path):
    repo = ready.inv09.REPO
    baseline = ready.inv09.run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=repo)
    return ready.check_pin(path, (repo / path).read_bytes(), baseline)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    inv = ready.inv09
    if b'Version: 0.8.39+' not in inv.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    ready.frame.BASELINE = BASELINE
    with patch.object(inv, 'pinned', pinned):
        current, service = ready.frame.bind(solc)
        projection = inv.Projection(*inv.production(solc))
    ready.audit_reads(projection)
    ready.audit_sync_order(projection)
    ready.audit_read_layout(projection)
    audit_assignments(projection)
    storage = ready.load_checker('storage_check', 'PositionStorage')
    order = ready.load_checker('order_check', 'PositionOrder')
    with TemporaryDirectory(prefix='inv09-reservation-history-') as scratch:
        build(inv, lean, Path(scratch), projection, current, service, storage, order)


def audit_assignments(projection):
    projection.check(projection.body('CommitmentIndex', '_assignRetirementOrder'), """
        { require(lastRetirementOrder != type(uint64).max, 'Retirement order exhausted');
          retirementOrder[id] = ++lastRetirementOrder; }
    """)
    create = projection.body('CommitmentIndex', '_create')['statements']
    projection.check(create[-1], """
        if (batch != 0) {
            if (order == 0) _assignRetirementOrder(id);
            else {
                retirementOrder[id] = order;
                if (lastRetirementOrder < order) lastRetirementOrder = order;
            }
            _syncReservation(id, commitment - remainingCommitment);
        }
    """)
    transfer = projection.body('CommitmentIndex', 'transferTo')['statements']
    resets = [stmt for stmt in transfer if stmt['nodeType'] == 'IfStatement'
              and projection.source(stmt['condition']) == 'receiver.batch != 0']
    if len(resets) != 1:
        raise SystemExit('Expected one queued receiver order reset')
    projection.check(resets[0], """
        if (receiver.batch != 0) {
            _syncReservation(receiverId, 0);
            _assignRetirementOrder(receiverId);
        }
    """)
    reinsert = projection.body('CommitmentIndex', '_reinsert')['statements']
    projection.check(reinsert[-1], '''_syncReservation(leaf.positionId,
        position.batch == 0 || leaf.commitment == 0 ? 0 : leaf.commitment - leaf.retainedCommitment)''')
    print('Checked allocation, supplied order, clear-before-reassignment and reinsert sites', flush=True)


def build(inv, lean, scratch, projection, current, service, storage, order):
    env = dict(os.environ, LEAN_PATH=str(scratch))

    def check(module, output=True):
        flags = ['-o', scratch / module.with_suffix('.olean').name] if output else []
        subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                        *flags, module], env=env, check=True)

    def generate(name, content):
        path = scratch / f'{name}.lean'
        path.write_text(content)
        check(path)

    check(INV / 'Word.lean')
    generate('CurrentSource', current)
    for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
        check(INV / f'{name}.lean')
    generate('ServiceSource', service)
    for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                 'ServiceFrame/ServiceFrame', 'Catalogue/Catalogue'):
        check(INV / f'{name}.lean')
    generate('PositionLayout', storage.layout_source(projection, inv.BASE))
    generate('PositionOrderSource', order.bind_layout(inv, projection))
    for name in ('PositionStorage/PositionStorage', 'PositionOrder/PositionOrder',
                 'ReadyRead/ReadHistory', 'ReadyRead/ReadyRead'):
        check(INV / f'{name}.lean')
    for name in ('Fenwick', 'ReservationHistory', 'Composition', 'Examples'):
        check(HERE / f'{name}.lean')
    check(HERE / 'Audit.lean', output=False)


if __name__ == '__main__':
    main()
