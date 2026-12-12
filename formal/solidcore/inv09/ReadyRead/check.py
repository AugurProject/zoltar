#!/usr/bin/env python3
"""Replay the Ready read composition from pinned Solidity and fresh Lean imports."""

import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location('frame_check', HERE.parent / 'ServiceFrame/check.py')
frame = importlib.util.module_from_spec(spec)
spec.loader.exec_module(frame)

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
inv09 = frame.inv09
load_checker = frame.load_checker


def check_pin(path, data, baseline):
    if path == inv09.CATALOGUE:
        data = data.replace(b'\r\n', b'\n')
        baseline = baseline.replace(b'\r\n', b'\n')
    if not PR3.matches(path, baseline, data):
        raise SystemExit(f'Source drift: {path}')
    return data


def pinned(path):
    data = (inv09.REPO / path).read_bytes()
    baseline = inv09.run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=inv09.REPO)
    return check_pin(path, data, baseline)


def audit_pin_controls():
    catalogue = inv09.CATALOGUE
    canonical = pinned(catalogue)
    check_pin(catalogue, canonical.replace(b'\n', b'\r\n'), canonical)
    wording = b'Completing a retirement cannot withdraw capital'
    if canonical.count(wording) != 1:
        raise SystemExit('Missing unique catalogue wording control')
    solidity = 'solidity/' + inv09.BASE + 'SecurityPoolCommitmentIndex.sol'
    source = pinned(solidity)
    crlf_source = source.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
    other_source = source.replace(b'\r\n', b'\n') if crlf_source == source else crlf_source
    for path, changed, expected in (
        (catalogue, canonical.replace(wording, b'Completing a retirement can withdraw capital'), canonical),
        (solidity, other_source, source),
    ):
        try:
            check_pin(path, changed, expected)
        except SystemExit as error:
            if str(error) != f'Source drift: {path}':
                raise
        else:
            raise SystemExit(f'Pin accepted drift: {path}')
    print('Checked catalogue CRLF acceptance, wording drift rejection and byte-exact Solidity pins')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    if b'Version: 0.8.39+' not in inv09.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv09.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    frame.BASELINE = BASELINE
    audit_pin_controls()
    with patch.object(inv09, 'pinned', pinned):
        current, service = frame.bind(solc)
        projection = inv09.Projection(*inv09.production(solc))
    storage = load_checker('storage_check', 'PositionStorage')
    order = load_checker('order_check', 'PositionOrder')
    writer = load_checker('writer_check', 'WriterHistory')
    walk = load_checker('service_check', 'Service').walk
    storage.audit_projection(projection)
    writer.audit_writes(projection, walk)
    order.audit_topology(inv09, projection, walk, writer.root_target)
    load_checker('catalogue_check', 'Catalogue').audit_entrypoints(projection, walk)
    audit_reads(projection)
    audit_sync_order(projection)
    audit_read_layout(projection)
    with TemporaryDirectory(prefix='inv09-ready-read-') as scratch:
        build = Path(scratch)
        env = dict(os.environ, LEAN_PATH=str(build))

        def check(module, output=True):
            flags = ['-o', build / module.with_suffix('.olean').name] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        def generate(name, content):
            path = build / f'{name}.lean'
            path.write_text(content)
            check(path)

        check(HERE.parent / 'Word.lean')
        generate('CurrentSource', current)
        for name in ('Path', 'Eligibility', 'Cursor', 'Completion'):
            check(HERE.parent / f'{name}.lean')
        generate('ServiceSource', service)
        for name in ('Service/ServiceCompletion', 'Mutation/Frame', 'WriterHistory/WriterHistory',
                     'ServiceFrame/ServiceFrame', 'Catalogue/Catalogue'):
            check(HERE.parent / f'{name}.lean')
        generate('PositionLayout', storage.layout_source(projection, inv09.BASE))
        generate('PositionOrderSource', order.bind_layout(inv09, projection))
        for name in ('PositionStorage/PositionStorage', 'PositionOrder/PositionOrder'):
            check(HERE.parent / f'{name}.lean')
        for name in ('ReadHistory', 'ReadyRead', 'Examples'):
            check(HERE / f'{name}.lean')
        check(HERE / 'Audit.lean', output=False)


def audit_reads(projection):
    refresh = projection.body('CommitmentTree', '_refresh')['statements']
    for statement, expected in zip(refresh[4:8], (
        'node.commitment = left.commitment + right.commitment',
        'node.price = left.price',
        'node.maximumPrice = right.maximumPrice',
        'node.positionId = left.positionId',
    ), strict=True):
        projection.check(statement, expected)
    insert = projection.body('CommitmentTree', '_insert')['statements']
    projection.check(insert[2], 'leaf.maximumPrice = leaf.price')
    projection.check(projection.body('CommitmentTree', '_before'),
        '{ return a.price < b.price || (a.price == b.price && a.positionId < b.positionId); }')
    account = projection.body('CommitmentIndex', 'accountOf')['statements']
    projection.check(account[4], 'account.batch = position.batch')
    projection.check(projection.body('CommitmentIndex', '_queuedAhead'), """
        { uint256 cursor = retirementOrder[id];
          if (cursor == 0) return 0;
          --cursor;
          while (cursor != 0) {
            ahead += retirementSums[cursor];
            cursor &= cursor - 1;
          } }
    """)
    projection.check(projection.body('CommitmentIndex', '_syncReservation'), """
        { uint256 old = reservedReduction[id];
          if (old == amount) return;
          uint256 cursor = retirementOrder[id];
          require(cursor != 0, 'Retirement order missing');
          reservedReduction[id] = amount;
          while (cursor <= uint256(1) << 64) {
            if (amount > old) retirementSums[cursor] += amount - old;
            else retirementSums[cursor] -= old - amount;
            cursor += cursor & (~cursor + 1);
          } }
    """)
    print('Checked cache repair, account reads, reservation point update and prefix read')


def audit_sync_order(projection):
    # The base projection checks the entire request, including the final call.
    # Check the whole successful retirement order around the shared clear.
    projection.check(projection.body('CommitmentIndex', 'retire'), """
        { RetirementPreview memory preview = previewRetirement(id, acceptedPrice, demand);
          if (preview.status == RetirementStatus.NotRetiring) return result;
          _touch(id);
          _promote();
          if (preview.status != RetirementStatus.Ready) return result;
          Position storage position = positions[id];
          Node storage leaf = nodes[position.node];
          _detach(position.batch, position.node);
          result.commitment = preview.commitmentReduction;
          _syncReservation(id, 0);
          if (leaf.retainedCommitment == 0) {
            result.rep = leaf.rep;
            // Detached above, so the closed leaf has no ancestors.
            leaf.retired = true;
          } else {
            leaf.commitment = leaf.retainedCommitment;
            _reinsert(position);
            result.boundaryPositionId = id;
          } }
    """)
    print('Checked the clear after detach and before both Ready suffixes')


def audit_read_layout(projection):
    index = 'SecurityPoolCommitmentIndex'
    layout = projection.contracts[f'{inv09.BASE}{index}.sol'][index]['storageLayout']
    expected = {
        'currentBatch': ('4', 12, 'uint96'),
        'nextBatch': ('5', 0, 'uint96'),
        'importsOpen': ('9', 0, 'bool'),
        'retirementOrder': ('6', 0, 'mapping(uint96 => uint64)'),
        'reservedReduction': ('7', 0, 'mapping(uint96 => uint256)'),
        'retirementSums': ('8', 0, 'mapping(uint256 => uint256)'),
    }
    observed = {
        f['label']: (f['slot'], f['offset'], layout['types'][f['type']]['label'])
        for f in layout['storage'] if f['label'] in expected
    }
    if observed != expected:
        raise SystemExit(f'Unexpected root selector or reservation layout: {observed}')
    print('Checked root selector and reservation layouts', flush=True)


if __name__ == '__main__':
    main()
