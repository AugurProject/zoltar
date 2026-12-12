#!/usr/bin/env python3
"""Replay the queued-order origin proof against published production sources."""

import argparse
import os
from pathlib import Path
import re
import runpy
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest.mock import patch
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[3]
BASE = '4e35331bccf864d51559617cd82986ab517b20bc'


def archive(repo):
    data = subprocess.check_output(['git', 'archive', BASE], cwd=REPO)
    subprocess.run(['tar', '-xf', '-', '-C', repo], input=data, check=True)
    PR3.overlay(repo, REPO)
    objects = subprocess.check_output(
        ['git', 'rev-parse', '--path-format=absolute', '--git-path', 'objects'],
        cwd=REPO, text=True).strip()
    subprocess.run(['git', 'init', '-q', str(repo)], check=True)
    (repo / '.git/objects/info/alternates').write_text(objects + '\n')
    subprocess.run(['git', 'read-tree', BASE], cwd=repo, check=True)


def bind(projection, walk):
    index = 'SecurityPoolCommitmentIndex'
    tree = 'SecurityPoolCommitmentTree'
    ledger = 'SecurityPoolCapitalLedger'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'
    contracts = {
        node['name']: node for entry in projection.sources.values() for node in entry['ast']['nodes']
        if node['nodeType'] == 'ContractDefinition'
    }
    position, = (node for node in contracts[tree]['nodes']
                 if node['nodeType'] == 'StructDefinition' and node['name'] == 'Position')
    batch, = (node for node in position['members'] if node['name'] == 'batch')
    functions = {
        node['id']: (contract, node) for contract, declaration in contracts.items()
        for node in declaration['nodes'] if node['nodeType'] == 'FunctionDefinition'
    }
    expected = {
        '_assignRetirementOrder': {(index, '_create'), (index, 'requestRetirement'), (index, 'transferTo')},
        '_reinsert': {(index, method) for method in
                      ('replace', 'split', 'moveRepairAuctionShare', 'transferTo', 'retire')},
        'requestRetirement': {(ledger, '_setCommitment')},
        'takeover': {(lifecycle, 'takeOver')},
    }
    targets = {id_: node['name'] for id_, (contract, node) in functions.items()
               if contract == index and node['name'] in expected}
    callers = {name: set() for name in expected}
    batch_writers = set()
    for contract, function in functions.values():
        for node in walk(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                called = targets.get(node['expression'].get('referencedDeclaration'))
                if called is not None:
                    callers[called].add((contract, function['name']))
            if node['nodeType'] == 'Assignment':
                target = node['leftHandSide']
            elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            else:
                continue
            if any(part.get('referencedDeclaration') == batch['id'] for part in walk(target)):
                batch_writers.add((contract, function['name']))
    if callers != expected or batch_writers != {(index, 'requestRetirement'), (index, '_reinsert')}:
        raise SystemExit(f'Unexpected queued-order callers or batch writers: {callers}, {batch_writers}')

    rows = {
        ('CommitmentIndex', 'initialize'): ('nextBatch = 1;',),
        ('CommitmentIndex', '_create'): (
            'require(lastPositionId != type(uint96).max,', 'id = ++lastPositionId;',
            'positions[id] = Position({owner: owner, batch: batch, node: node,',
            '_insert(batch, node);', 'if (batch != 0) {',
            'if (order == 0) _assignRetirementOrder(id);', 'retirementOrder[id] = order;',
            'if (lastRetirementOrder < order) lastRetirementOrder = order;',
            '_syncReservation(id, commitment - remainingCommitment);',
        ),
        ('CommitmentIndex', 'create'): ('_create(owner, 0, rep, commitment, maxHealthyPrice, 0, 0)',),
        ('CommitmentIndex', 'requestRetirement'): (
            'Position storage position = positions[id];', 'position.batch = nextBatch;',
            '_assignRetirementOrder(id);', '_syncReservation(id, leaf.commitment - remainingCommitment);',
        ),
        ('CommitmentIndex', 'split'): (
            'Position storage source = positions[id];', 'uint96 batch = source.batch;',
            '_reinsert(source);',
            'receiverId = _create(receiver, batch, rep, commitment, receiverMaxPrice, remaining, 0);',
        ),
        ('CommitmentIndex', 'replace'): (
            'Position storage position = positions[id];', 'leaf.commitment = commitment;', '_reinsert(position);',
        ),
        ('CommitmentIndex', 'transferTo'): (
            'Position storage source = positions[sourceId];', 'Position storage receiver = positions[receiverId];',
            'if (receiver.batch != 0) {', '_syncReservation(receiverId, 0);',
            '_assignRetirementOrder(receiverId);', '_reinsert(source);', '_reinsert(receiver);',
        ),
        ('CommitmentIndex', 'retire'): (
            'Position storage position = positions[id];', '_syncReservation(id, 0);',
            'if (leaf.retainedCommitment == 0) {', 'leaf.retired = true;',
            'leaf.commitment = leaf.retainedCommitment;', '_reinsert(position);',
        ),
        ('CommitmentIndex', 'accountOf'): (
            'Position storage position = positions[id];', 'if (position.node == 0) return account;',
            'account.batch = position.batch;', '_preview(position.node);', 'account.commitment = leaf.commitment;',
        ),
        ('CapitalLifecycleDelegate', 'takeOver'): (
            'commitmentIndex.takeover(id,', 'if (repaired == 0) return 0;', '_settleOwner(receiverOwner);',
            '_transferTakeoverPosition(id,',
        ),
        ('CapitalLifecycleDelegate', '_transferTakeoverPosition'): (
            'receiverId = receiver.positionId;', 'if (receiverId == 0) {',
            'receiverId = commitmentIndex.split(id,', 'receiver.positionId = receiverId;',
            'commitmentIndex.transferTo(id, receiverId,', '_replaceAndClear(receiverId,',
        ),
        ('CommitmentIndex', 'takeover'): ('cured = cure(id,', 'source = accountOf(id);'),
        ('CommitmentIndexDeployer', 'create'): ('SecurityPoolBoundClones.create(', 'index.initialize();'),
        ('CapitalLedger', '_setCommitment'): (
            'id = owners[_capitalOwner()].account.positionId;', 'commitmentIndex.requestRetirement(id,',
        ),
    }
    for (contract, method), fragments in rows.items():
        body, = (fn['body'] for name, fn in functions.values()
                 if name == 'SecurityPool' + contract and fn['name'] == method)
        tail = ' '.join(projection.source(body).split())
        for fragment in fragments:
            _, found, tail = tail.partition(fragment)
            if not found:
                raise SystemExit(f'Missing {contract}.{method} fragment: {fragment}')

    layout = projection.contracts[f'contracts/statoblast/{index}.sol'][index]['storageLayout']
    fields = {field['label']: layout['types'][field['type']] for field in layout['storage']}
    types = layout['types']
    if (fields['lastRetirementOrder']['label'] != 'uint64' or
            types[fields['retirementOrder']['key']]['label'] != 'uint96' or
            types[fields['retirementOrder']['value']]['label'] != 'uint64' or
            fields['lastPositionId']['label'] != 'uint96' or
            batch['typeDescriptions']['typeString'] != 'uint96'):
        raise SystemExit('Unexpected queued-order word types')
    print(f'Checked queued-order writers, operands and readback at {BASE[:10]}', flush=True)


def audit(output, expected):
    pattern = r"'Inv09\.QueuedOrder\.([\w.]+)' depends on axioms: \[([^\]]+)\]"
    matches = re.findall(pattern, output)
    found = {name: set(axioms.replace(',', ' ').split()) for name, axioms in matches}
    if len(matches) != len(found) or found != expected or re.sub(pattern, '', output).strip():
        raise SystemExit(f'Unexpected queued-order axiom reports:\n{output}')
    print(output, end='', flush=True)


def load_dependency(path):
    loaded = runpy.run_path(path)
    if Path(path).parent.name == 'OrderHistory':
        build = loaded['reservation'].build
        standalone = {'Examples.lean', 'Audit.lean'}

        def compile_import(command, **options):
            source = Path(command[-1])
            if source.parent.name == 'ReservationHistory' and source.name in standalone:
                return
            subprocess.run(command, **options)

        # Only this dependency builder uses the filtered runner.
        build.__globals__['subprocess'] = SimpleNamespace(run=compile_import)
    return loaded


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('lean', 'solc', 'solidcore'):
        parser.add_argument(f'--{name}', type=Path, required=True)
    args = parser.parse_args()
    lean, solc, solidcore = args.lean.resolve(), args.solc.resolve(), args.solidcore.resolve()
    with TemporaryDirectory(prefix='inv09-queued-order-') as scratch:
        repo, work = Path(scratch) / 'source', Path(scratch) / 'build'
        repo.mkdir()
        work.mkdir()
        archive(repo)
        published = runpy.run_path(str(repo / 'formal/solidcore/inv09/SettledExports/replay.py'))
        replay = published['replay']
        writer = runpy.run_path(str(repo / 'formal/solidcore/inv09/WriterHistory/check.py'))

        def bind_both(projection, walk):
            writer['audit_writes'](projection, walk)
            published['audit_writes'](projection, walk)
            bind(projection, walk)

        # Build dependencies only. The historical SettledExports fixture suite is not selected.
        with patch.dict(replay.__globals__, {
            'audit_writes': bind_both,
            'runpy': SimpleNamespace(run_path=load_dependency),
            'AXIOMS': {'SettledExports': published['AXIOMS']['SettledExports']},
        }):
            replay(repo, work, lean, solc, solidcore)

        roots = [work, work / 'order', work / 'delivery', solidcore / '.lake/build/lib/lean',
                 *sorted((solidcore / '.lake/packages').glob('*/.lake/build/lib/lean'))]
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
        env.pop('LEAN_SRC_PATH', None)
        pe = {'propext'}
        for name, expected in (
            ('Origin', {
                'assignNext_readback': pe, 'create_readback': pe,
                'create_fallback_readback': pe, 'Reachable.ordered': pe,
            }),
            ('QueuedOrder', {
                'export_order_readback': pe,
                'export_order_positive': pe,
                'child_copies_order': pe,
                'reachable_import': pe | {'Quot.sound', 'Classical.choice'},
            }),
        ):
            src = work / f'{name}.lean'
            src.write_bytes((HERE / src.name).read_bytes())
            result = subprocess.run(
                [lean, '-DwarningAsError=true', '-o', work / f'{name}.olean', src.name],
                cwd=work, env=env, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if result.returncode:
                raise SystemExit(result.stdout)
            audit(result.stdout, expected)
    print('INV-09 queued-order replay passed')


if __name__ == '__main__':
    main()
