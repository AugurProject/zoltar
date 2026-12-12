"""Check the baseline Solidity writer and call inventory and rebuild the INV-09 bridge."""

import argparse
import os
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
INV = HERE.parent
FORMAL = INV.parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
sys.dont_write_bytecode = True


def audit_writers(projection, walk, root_target):
    prefix = 'SecurityPool'
    index = prefix + 'CommitmentIndex'
    tree = prefix + 'CommitmentTree'
    state = prefix + 'CapitalState'
    ledger = prefix + 'CapitalLedger'
    lifecycle = prefix + 'CapitalLifecycleDelegate'
    contracts = {
        node['name']: node for source in projection.sources.values()
        for node in source['ast']['nodes'] if node['nodeType'] == 'ContractDefinition'
    }
    node_type, = (node for node in contracts[tree]['nodes']
                  if node['nodeType'] == 'StructDefinition' and node['name'] == 'Node')
    expected = {
        'retainedCommitment': {(tree, '_refresh'), (index, '_transferRemaining'),
                               (index, '_reinsert'), (index, 'requestRetirement'),
                               (index, 'moveRepairAuctionShare'), (index, 'transferTo')},
        'demandAttoEth': {(ledger, 'setDemand'), (ledger, 'synchronizeDemand'),
                         (lifecycle, 'recordSettlementRepair'), (lifecycle, 'finishForkImport')},
        'conservativePrice': {(lifecycle, 'acceptPrice')},
        'priceValidUntil': {(lifecycle, 'acceptPrice')},
        'retirementCashAttoRep': {(state, '_settleOwner'), (ledger, '_serveRetirement')},
    }
    declarations = {node['id']: node['name'] for node in
                    [*contracts[state]['nodes'], *node_type['members']]
                    if node['nodeType'] == 'VariableDeclaration' and node['name'] in expected}
    if set(declarations.values()) != set(expected) or len(declarations) != len(expected):
        raise SystemExit('Retirement and ledger writer declarations changed')
    actual = {field: set() for field in expected}
    for owner, contract in contracts.items():
        for function in contract['nodes']:
            if function['nodeType'] != 'FunctionDefinition':
                continue
            for node in walk(function.get('body')):
                if node['nodeType'] == 'Assignment':
                    target = node['leftHandSide']
                elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                    target = node['subExpression']
                else:
                    continue
                targets = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
                for part in targets:
                    field = declarations.get(root_target(part)) if part is not None else None
                    if field is not None:
                        actual[field].add((owner, function['name']))
    if actual != expected:
        raise SystemExit(f'Unexpected retained, price, demand or cash writers: {actual}')
    projection.check(projection.body('CommitmentIndex', '_transferRemaining'), """
        { if (source.retainedCommitment > commitment) {
              transferred = source.retainedCommitment - commitment;
              source.retainedCommitment = commitment;
          } }
    """)
    projection.check(projection.body('CommitmentIndex', '_reinsert'), """
        { Node storage leaf = nodes[position.node];
          if (leaf.retainedCommitment != 0 && leaf.commitment <= leaf.retainedCommitment) {
              leaf.retainedCommitment = 0;
              position.batch = 0;
          }
          if (leaf.commitment != 0) _insert(position.batch, position.node);
          _syncReservation(leaf.positionId, position.batch == 0 || leaf.commitment == 0 ?
              0 : leaf.commitment - leaf.retainedCommitment); }
    """)
    ledger_request = projection.body('CapitalLedger', '_setCommitment')['statements']
    for statement, expected_statement in zip(ledger_request[-3:], (
        'if (isPriceValid()) current -= _cure(id, commitment, commitment == 0)',
        'if (current > commitment && !pending) commitmentIndex.requestRetirement('
        'id, commitment, minimumCommitmentAttoEth)',
        '_serveRetirement(id)',
    ), strict=True):
        projection.check(statement, expected_statement)
    accept = projection.body('CapitalLifecycleDelegate', 'acceptPrice')['statements']
    projection.check(accept[0], 'uint256 uncertainty = feed.targetPriceErrorForDispute()')
    projection.check(accept[3], 'conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty)')
    projection.check(accept[4], 'liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty)')
    cure = projection.body('CommitmentIndex', 'cure')['statements']
    projection.check(cure[0], 'Account memory account = accountOf(id)')
    projection.check(cure[2], 'uint256 supported = repBackedAmount(account.rep, multiplier, price)')
    projection.check(cure[4], 'if (supported >= account.commitment) { '
                     'positions[id].healthyMutationEpoch = healthObservationEpoch; return result; }')
    projection.check(projection.body('CapitalLifecycleDelegate', 'cure')['statements'][1],
                     'SecurityPoolCommitmentIndex.Cure memory result = commitmentIndex.cure(id, '
                     'liquidationPrice, host.securityMultiplierBps(), host.minimumCommitmentAttoEth(), '
                     'demandAttoEth, target, ownerExit)')
    delegate = projection.body('CapitalLifecycleDelegate', 'cure')['statements']
    for statement, expected_statement in zip(delegate[2:], ('removed = result.removed', '_recordCure(id, result)'), strict=True):
        projection.check(statement, expected_statement)
    projection.check(projection.body('CapitalLifecycleDelegate', '_recordCure')['statements'][0],
                     'if (result.removed == 0) return')
    transfer = projection.body('CommitmentIndex', 'transferTo')['statements']
    for statement, expected_statement in zip(transfer[-13:], (
        '_detach(source.batch, source.node)',
        '_detach(receiver.batch, receiver.node)',
        'if (receiver.batch != 0) { _syncReservation(receiverId, 0); _assignRetirementOrder(receiverId); }',
        'from.rep -= rep',
        'from.commitment -= commitment',
        'from.price = sourceMaxPrice',
        'to.rep += rep',
        'to.commitment += commitment',
        'to.price = receiverMaxPrice',
        'uint256 transferredRemaining = _transferRemaining(from, from.commitment)',
        'if (receiver.batch != 0 && to.retainedCommitment + transferredRemaining >= minimumCommitment) to.retainedCommitment += transferredRemaining',
        '_reinsert(source)',
        '_reinsert(receiver)',
    ), strict=True):
        projection.check(statement, expected_statement)
    retire = projection.body('CommitmentIndex', 'retire')['statements']
    for statement, expected_statement in zip(retire[-4:-1], (
        '_detach(position.batch, position.node)',
        'result.commitment = preview.commitmentReduction',
        '_syncReservation(id, 0)',
    ), strict=True):
        projection.check(statement, expected_statement)
    retirement_arm = retire[-1]
    projection.check(retirement_arm['condition'], 'leaf.retainedCommitment == 0')
    projection.check(retirement_arm['trueBody']['statements'][-1], 'leaf.retired = true')
    residual = retirement_arm['falseBody']['statements']
    projection.check(residual[0], 'leaf.commitment = leaf.retainedCommitment')
    projection.check(residual[1], '_reinsert(position)')
    insert = projection.body('CommitmentTree', '_insert')['statements']
    projection.check(insert[1], 'uint256 cursor = roots[batch]')
    projection.check(insert[3]['condition'], 'cursor == 0')
    projection.check(insert[3]['trueBody'], '{ roots[batch] = leafId; leaf.parent = 0; return; }')
    projection.check(insert[6], 'uint256 branch = ++lastNode')
    create = projection.body('CommitmentIndex', '_create')['statements']
    projection.check(create[5], 'positions[id] = Position({owner: owner, batch: batch, node: node, '
                     'retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch})')
    projection.check(create[6], '_insert(batch, node)')
    print('Checked transfer and retirement write order and the child branch allocation', flush=True)
    split_body = projection.body('CommitmentIndex', 'split')
    tail = ' '.join(projection.source(split_body).split())
    for fragment in (
        'uint96 batch = source.batch;',
        'leaf.commitment -= commitment;',
        'uint256 remaining = _transferRemaining(leaf, leaf.commitment);',
        'if (remaining < minimumCommitment) remaining = 0;',
        '_reinsert(source);',
        'receiverId = _create(receiver, batch, rep, commitment, receiverMaxPrice, remaining, 0);',
    ):
        _, found, tail = tail.partition(fragment)
        if not found:
            raise SystemExit(f'Missing split readback operand: {fragment}')
    for contract, method, fragment in (
        ('', '_createCapital', 'capital.initialize(deployers.commitments.create(address(capital)),'),
        ('CapitalLedger', 'initialize', 'commitmentIndex = index;'),
        ('CapitalLifecycleDelegate', 'importChoice',
         'uint96 id = commitmentIndex.importPosition(owner, position.rep, position.commitment,'),
        ('CommitmentIndex', '_create', 'uint256 node = ++lastNode;'),
    ):
        body = ' '.join(projection.source(projection.body(contract, method)).split())
        if fragment not in body:
            raise SystemExit(f'Missing child identity or creation operand in {contract}.{method}: {fragment}')
    index_path = next(path for path in projection.contracts if path.endswith(f'/{index}.sol'))
    layout = projection.contracts[index_path][index]['storageLayout']
    for label, slot, kind in (('lastPositionId', '4', 'uint96'), ('lastNode', '0', 'uint256'),
                              ('roots', '3', 'mapping(uint96 => uint256)')):
        field, = (field for field in layout['storage'] if field['label'] == label)
        actual = field['slot'], field['offset'], layout['types'][field['type']]['label']
        if actual != (slot, 0, kind):
            raise SystemExit(f'Unexpected allocation counter layout for {label}: {actual}')
    preview = projection.body('CommitmentTree', '_preview')['statements']
    projection.check(preview[0], 'retired = nodes[leafId].retired')
    projection.check(projection.body('CommitmentIndex', 'accountOf'), """
        { Position storage position = positions[id];
          if (position.node == 0) return account;
          Node storage leaf = nodes[position.node];
          account.owner = position.owner;
          account.batch = position.batch;
          account.maxHealthyPrice = leaf.price;
          account.remainingCommitment = leaf.retainedCommitment;
          (bool retired, uint256 ethFees) = _preview(position.node);
          account.ethFees = ethFees;
          if (retired) {
              if (!position.retiredRepClaimed) account.releasedRep = leaf.rep;
          } else {
              account.rep = leaf.rep;
              account.commitment = leaf.commitment;
          } }
    """)
    print('Checked allocation counter layout and accountOf retirement branch', flush=True)
    print('Checked typed retained, price, demand and retirement cash writer inventory', flush=True)


def replay(args, work):
    ready = runpy.run_path(str(INV / 'ReadyExecution/replay.py'))
    inv = ready['inv']

    def pinned(path):
        baseline = inv.run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=inv.REPO)
        return ready['ready'].check_pin(path, (inv.REPO / path).read_bytes(), baseline)

    for name in ('solc', 'lean'):
        version = subprocess.check_output([getattr(args, name), '--version'], text=True)
        expected = {'solc': '0.8.39+commit.ce47f2c8.', 'lean': 'version 4.36.0,'}
        if expected[name] not in version:
            raise SystemExit(f'Unexpected {name} version: {version}')
    prove = ready['prove']
    with patch.dict(prove.__globals__, {'BASELINE': BASELINE, 'pinned': pinned}), \
         patch.object(inv, 'BASELINE', BASELINE):
        prove(args.solc, args.lean, work)

    order = runpy.run_path(str(INV / 'OrderHistory/check.py'))
    migration = order['migration_projection']
    with patch.dict(migration.__globals__, {'BASELINE': BASELINE, 'pinned': pinned}):
        projection = migration(args.solc)
    order['audit_flow'](projection)
    service = ready['ready'].load_checker('service_check', 'Service')
    writer = ready['ready'].load_checker('writer_check', 'WriterHistory')
    order['audit_inventory'](projection, service.walk, writer.root_target)
    order['audit_migration_callers'](projection, service.walk)
    queued = runpy.run_path(str(INV / 'QueuedOrder/replay.py'))['bind']
    with patch.dict(queued.__globals__, {'BASE': BASELINE}):
        queued(projection, service.walk)
    runpy.run_path(str(INV / 'SettledExports/replay.py'))['audit_writes'](projection, service.walk)
    audit_writers(projection, service.walk, writer.root_target)

    roots = [work, *args.export_imports]
    env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, roots)))
    env.pop('LEAN_SRC_PATH', None)

    def check(source, build=True):
        flags = ['-o', work / source.with_suffix('.olean').name] if build else []
        return subprocess.check_output([args.lean, '-DwarningAsError=true',
            '--root=' + str(source.parent), *flags, source], env=env, stderr=subprocess.STDOUT, text=True)

    for name in ('inv27/Current/Inv27Current', 'inv09/OrderHistory/OrderHistory', 'inv12/ExportInventory/ExportInventory',
                 'inv12/PendingHistory/PendingHistory', 'inv09/SettledExports/SettledExports',
                 'inv09/QueuedOrder/QueuedOrder'):
        pinned('formal/solidcore/' + name + '.lean')
        check(FORMAL / (name + '.lean'))
    for name in ('Retained', 'Accounting', 'Exports', 'Examples', 'RequestReturn'):
        check(HERE / (name + '.lean'))
    audit = check(HERE / 'Audit.lean', build=False)
    if audit != (HERE / 'axioms.txt').read_text():
        raise SystemExit(f'Unexpected exact axiom report:\n{audit}')
    print(audit, end='')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ('solc', 'lean'):
        parser.add_argument('--' + name, type=lambda s: Path(s).resolve(), required=True)
    parser.add_argument('--export-imports', nargs='+', type=lambda s: Path(s).resolve(), required=True,
                        help='Checked FreezeInventory dependency roots, including Delivery and SolidCore')
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv09-retirement-accounting-') as scratch:
        try:
            replay(args, Path(scratch))
        except subprocess.CalledProcessError as error:
            raise SystemExit(error.output or str(error)) from error


if __name__ == '__main__':
    main()
