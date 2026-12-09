#!/usr/bin/env python3
"""Replay canonical retirement-order import on pinned production sources."""

import argparse
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location('reservation_check',
                                              HERE.parent / 'ReservationHistory/check.py')
reservation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(reservation)
ready = reservation.ready
inv = ready.inv09
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'


def pinned(path):
    baseline = inv.run('git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=inv.REPO)
    return ready.check_pin(path, (inv.REPO / path).read_bytes(), baseline)


def migration_projection(solc):
    request = {
        'language': 'Solidity',
        'sources': {path: {'urls': [path]}
                    for path in (inv.BASE + 'SecurityPool.sol',
                                 inv.BASE + 'SecurityPoolForkCoordinator.sol')},
        'settings': {'outputSelection': {'*': {'': ['ast'], '*': ['storageLayout']}}},
    }
    # This imported compatibility contract has a fixed 0.8.28 pragma.
    # Normalize only the in-memory compiler input, preserving all AST offsets.
    oracle = inv.BASE + 'openOracle/'
    request['settings']['remappings'] = [f'@openzeppelin/={oracle}openzeppelin/']
    for name in ('OpenOracle.sol', 'interfaces/ISignatureTransfer.sol', 'libraries/Errors.sol'):
        path = oracle + name
        original = pinned('solidity/' + path).decode()
        request['sources'][path] = {
            'content': original.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1),
        }
    output = json.loads(inv.run(solc, '--base-path', '.', '--standard-json',
                               cwd=inv.REPO / 'solidity', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    sources = output['sources']
    contents = {entry['id']: pinned('solidity/' + name) for name, entry in sources.items()}
    print(f'Pinned {len(contents)} migration compiler inputs at {BASELINE}')
    return inv.Projection(sources, contents, output['contracts'])


def audit_flow(projection):
    # Ordered fragments of compiler-delimited bodies. The enclosing files are
    # byte-pinned, including access modifiers, arguments and callback paths.
    rows = {
        ('CapitalLifecycleDelegate', 'exportChoice'): (
            'require(frozen && !owners[owner].exported,',
            '_settleOwner(owner);', 'uint96 id = account.positionId;',
            'commitmentIndex.accountOf(id)',
            'if (position.batch != 0) batch = position.batch == commitmentIndex.currentBatch() ? 1 : 2;',
            'remainingCommitment: position.remainingCommitment, retirementOrder: commitmentIndex.retirementOrder(id)',
            'owners[owner].exported = true;',
        ),
        ('CapitalLedger', 'exportChoice'): (
            'address(lifecycleDelegate())', 'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.exportChoice, (owner))), (ChoicePosition, uint256))',
        ),
        ('ForkCoordinator', 'choose'): (
            '_freeze(source);', '!choices[source][msg.sender].recorded',
            'uint248 child = _prepare(source, outcome);',
            'securityPool().capitalLedger(source)', 'parentCapital.exportChoice(msg.sender)',
            'branch.chosenBacking += rep;', 'branch.chosenCommitment += commitment;',
            'choices[source][msg.sender] = Choice(outcome, true);',
            'securityPool().capitalLedger(child).importChoice(msg.sender, position, target);',
        ),
        ('ForkCoordinator', '_prepare'): (
            'child = zoltar().getChildUniverseId(parent, outcome);',
            'securityPool().prepareForkChild(parent, outcome);',
        ),
        ('', 'prepareForkChild'): (
            'address(capitalLedger[child]) == address(0)',
            '_createCapital(child).beginForkImport();',
        ),
        ('', '_createCapital'): (
            'capital = SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(capitalImplementation,',
            'bytes memory bindings = abi.encode(address(capital));',
            'capital.initialize(SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(commitmentIndexImplementation, bindings)),',
            'capitalLedger[universeId] = capital;',
        ),
        ('CapitalLedger', 'beginForkImport'): (
            'address(lifecycleDelegate())', 'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.beginForkImport, ())',
        ),
        ('CapitalLifecycleDelegate', 'beginForkImport'): (
            'importing = true;', 'commitmentIndex.initCohorts(1, 2);',
        ),
        ('CapitalLedger', 'importChoice'): (
            'address(lifecycleDelegate())', 'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.importChoice, (owner, position, target))',
        ),
        ('CapitalLifecycleDelegate', 'importChoice'): (
            'require(importing &&', 'account.positionId == 0 && account.freeAttoRep == 0',
            'position.commitment != 0 && position.rep != 0',
            'position.batch, position.remainingCommitment, position.retirementOrder);',
            'account.positionId = id;',
        ),
        ('CommitmentIndex', 'initCohorts'): (
            'nextBatch == 1 && lastPositionId == 0', 'currentBatch = currentId;',
            'nextBatch = nextId;', 'importsOpen = true;',
        ),
        ('CommitmentIndex', 'importPosition'): (
            'require(importsOpen,', 'batch == 0 || batch == currentBatch || batch == nextBatch',
            'remainingCommitment < commitment && (batch != 0 || remainingCommitment == 0)',
            '_create(owner, batch, rep, commitment, maxHealthyPrice, remainingCommitment, order)',
        ),
        ('CommitmentIndex', '_create'): (
            'id = ++lastPositionId;', 'positions[id] = Position(', '_insert(batch, node);',
        ),
        ('ForkCoordinator', '_settleBranchRepairAuction'): (
            'if (result.filledLots != 0)',
            'SecurityPoolCapitalLedger capital = securityPool().capitalLedger(child);',
            'capital.installRepairAuctionCohort(',
        ),
        ('CapitalLedger', 'installRepairAuctionCohort'): (
            'address(repairAuctionDelegate())', 'abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.install,',
        ),
        ('CapitalLedger', 'finishForkImport'): (
            'address(lifecycleDelegate())', 'abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.finishForkImport, (fundedDemand))',
        ),
        ('CapitalLifecycleDelegate', 'finishForkImport'): (
            'commitmentIndex.sealImports();', 'importing = false;',
        ),
        ('CommitmentIndex', 'sealImports'): ('require(importsOpen,', 'importsOpen = false;'),
        ('ForkCoordinator', '_finalize'): (
            '_settleBranchRepairAuction(child, branch)',
            'securityPool().capitalLedger(child).finishForkImport(',
            'clocks[child].ready = true;', 'securityPool().activateForkChild(child);',
        ),
    }
    for (contract, function), fragments in rows.items():
        tail = ' '.join(projection.source(projection.body(contract, function)).split())
        for fragment in fragments:
            _, found, tail = tail.partition(fragment)
            if not found:
                raise SystemExit(f'Missing {contract}.{function} fragment: {fragment}')
    print('Checked export, choice/import forwarding, fresh child preparation and seal order')


def audit_inventory(projection, walk, root_target):
    contracts = [node for entry in projection.sources.values() for node in entry['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition']
    index, = (c for c in contracts if c['name'] == 'SecurityPoolCommitmentIndex')
    expected = {
        'retirementOrder': {'_assignRetirementOrder', '_create'},
        'lastRetirementOrder': {'_assignRetirementOrder', '_create'},
        'reservedReduction': {'_syncReservation'},
        'retirementSums': {'_syncReservation'},
        'importsOpen': {'initCohorts', 'sealImports'},
    }
    fields = {n['id']: n['name'] for n in index['nodes']
              if n['nodeType'] == 'VariableDeclaration' and n['name'] in expected}
    if set(fields.values()) != set(expected):
        raise SystemExit('Missing index accounting field')
    writes = {field: set() for field in expected}
    functions = {n['id']: n for n in index['nodes'] if n['nodeType'] == 'FunctionDefinition'}
    callers = {key: set() for key in functions}
    for key, function in functions.items():
        for node in walk(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                called = node['expression'].get('referencedDeclaration')
                if called in functions:
                    callers[called].add(key)
            if node['nodeType'] == 'Assignment':
                target = node['leftHandSide']
            elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            else:
                continue
            targets = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
            for part in targets:
                field = fields.get(root_target(part)) if part is not None else None
                if field is not None:
                    writes[field].add(function['name'])
    if writes != expected:
        raise SystemExit(f'Unexpected accounting writers: {writes}')
    # Walk back from all direct accounting writers to every callable index entrypoint.
    pending = {key for key, f in functions.items()
               if any(f['name'] in writes[field] for field in expected if field != 'importsOpen')}
    visited = set()
    operational = set()
    while pending:
        key = pending.pop()
        visited.add(key)
        function = functions[key]
        pending.update(callers[key] - visited)
        if function['visibility'] in ('external', 'public') and function['name'] != 'importPosition':
            modifiers = {m['modifierName']['name'] for m in function['modifiers']}
            if 'operational' not in modifiers:
                raise SystemExit(f'Unguarded accounting writer: {function["name"]}')
            operational.add(function['name'])
    modifier, = (n for n in index['nodes'] if n.get('name') == 'operational')
    projection.check(modifier['body'], "{ require(!importsOpen, 'Commitment imports are open'); _; }")
    print(f'Checked index writer census. Operational writer entries: {", ".join(sorted(operational))}')


def audit_migration_callers(projection, walk):
    expected = {
        ('SecurityPoolCapitalLedger', 'exportChoice'): ('SecurityPoolForkCoordinator', 'choose'),
        ('SecurityPoolCapitalLedger', 'beginForkImport'): ('SecurityPool', 'prepareForkChild'),
        ('SecurityPoolCapitalLedger', 'importChoice'): ('SecurityPoolForkCoordinator', 'choose'),
        ('SecurityPoolCapitalLedger', 'finishForkImport'): ('SecurityPoolForkCoordinator', '_finalize'),
        ('SecurityPoolCapitalLedger', 'installRepairAuctionCohort'):
            ('SecurityPoolForkCoordinator', '_settleBranchRepairAuction'),
        ('SecurityPoolCommitmentIndex', 'initCohorts'):
            ('SecurityPoolCapitalLifecycleDelegate', 'beginForkImport'),
        ('SecurityPoolCommitmentIndex', 'sealImports'):
            ('SecurityPoolCapitalLifecycleDelegate', 'finishForkImport'),
    }
    functions = [(contract['name'], node)
                 for entry in projection.sources.values() for contract in entry['ast']['nodes']
                 if contract['nodeType'] == 'ContractDefinition' for node in contract['nodes']
                 if node['nodeType'] == 'FunctionDefinition']
    targets = {node['id']: (contract, node['name']) for contract, node in functions
               if (contract, node['name']) in expected}
    actual = {name: set() for name in expected}
    for contract, function in functions:
        for node in walk(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                called = targets.get(node['expression'].get('referencedDeclaration'))
                if called is not None:
                    actual[called].add((contract, function['name']))
    if actual != {target: {caller} for target, caller in expected.items()}:
        raise SystemExit(f'Unexpected migration callers: {actual}')
    print('Checked typed production callers of the migration ledger and index entrypoints')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    solc, lean = args.solc.resolve(), args.lean.resolve()
    if b'Version: 0.8.39+' not in inv.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    projection = migration_projection(solc)
    audit_flow(projection)
    service_check = ready.load_checker('service_check', 'Service')
    writer = ready.load_checker('writer_check', 'WriterHistory')
    audit_inventory(projection, service_check.walk, writer.root_target)
    audit_migration_callers(projection, service_check.walk)
    service_check.audit(projection)
    reservation.audit_assignments(projection)
    ready.audit_reads(projection)
    ready.audit_sync_order(projection)
    ready.audit_read_layout(projection)
    ready.frame.BASELINE = BASELINE
    with patch.object(inv, 'pinned', pinned):
        current, service = ready.frame.bind(solc)
    storage = ready.load_checker('storage_check', 'PositionStorage')
    order = ready.load_checker('order_check', 'PositionOrder')
    with TemporaryDirectory(prefix='inv09-order-history-') as scratch:
        build = Path(scratch)
        reservation.build(inv, lean, build, projection, current, service, storage, order)
        env = dict(os.environ, LEAN_PATH=str(build))
        for name in ('OrderHistory', 'OrderExamples', 'Audit'):
            flags = [] if name == 'Audit' else ['-o', build / f'{name}.olean']
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(HERE),
                            *flags, HERE / f'{name}.lean'], env=env, check=True)


if __name__ == '__main__':
    main()
