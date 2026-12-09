"""Rebuild the request and service proofs from pinned Solidity and fresh Lean objects."""

import argparse
import os
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
INV = HERE.parent
BASE = '4e35331bccf864d51559617cd82986ab517b20bc'


def audit_cohorts(source, walk, root_target):
    index = 'CommitmentIndex'
    tree = 'CommitmentTree'
    # Each roots[] write and tree helper carries the same batch argument.
    # Census the entry operands too, including the saved batch for split.
    calls = {
        '_attach': ['batch'] * 3, '_repair': ['batch'] * 2,
        '_insert': ['batch', 'nextBatch', 'position.batch'],
        '_detach': ['0', '0', 'position.batch', 'position.batch', 'receiver.batch',
                    'receiver.batch', 'source.batch', 'source.batch'],
        '_create': ['0', '0', 'batch', 'batch'],
    }
    declarations = {}
    actual = {name: [] for name in calls}
    fields = {}
    expected_writes = {
        'roots': ['roots[batch] = 0', 'roots[batch] = leafId', 'roots[batch] = newChild'],
        'nextBatch': ['++nextBatch', 'nextBatch = 1', 'nextBatch = nextId'],
        'currentBatch': ['currentBatch = 0', 'currentBatch = currentId', 'currentBatch = nextBatch'],
        'batch': ['position.batch = 0', 'position.batch = nextBatch'],
        'positions': ['positions[id] = Position({owner: owner, batch: batch, node: node, '
                      'retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch})'],
    }
    writes = {name: [] for name in expected_writes}
    functions = []
    for unit in source.sources.values():
        for contract in unit['ast']['nodes']:
            if contract.get('name') not in ('SecurityPool' + tree, 'SecurityPool' + index):
                continue
            for node in contract['nodes']:
                if node['nodeType'] == 'FunctionDefinition':
                    functions.append(node)
                    if node['name'] in calls:
                        declarations[node['id']] = node['name']
                elif node['nodeType'] == 'VariableDeclaration' and node['name'] in expected_writes:
                    fields[node['id']] = node['name']
                elif node['nodeType'] == 'StructDefinition' and node['name'] == 'Position':
                    batch, = (m for m in node['members'] if m['name'] == 'batch')
                    fields[batch['id']] = 'batch'
    for function in functions:
        for node in walk(function.get('body')):
            if node['nodeType'] == 'FunctionCall':
                name = declarations.get(node['expression'].get('referencedDeclaration'))
                if name:
                    actual[name].append(source.source(node['arguments'][1 if name == '_create' else 0]))
            if node['nodeType'] == 'Assignment':
                target = node['leftHandSide']
            elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                target = node['subExpression']
            else:
                continue
            parts = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
            for part in parts:
                name = fields.get(root_target(part)) if part is not None else None
                if name:
                    writes[name].append(source.source(node))
    for expected, found in ((expected_writes, writes), (calls, actual)):
        for name, items in expected.items():
            if sorted(items) != sorted(found[name]):
                raise SystemExit(f'Unexpected {name} cohort projection: {found[name]}')
    # Main: the bound capital ledger initializes a fresh clone once (nextBatch 0 -> 1).
    initializer, = (node for unit in source.sources.values() for contract in unit['ast']['nodes']
                    if contract.get('name') == 'SecurityPool' + index for node in contract['nodes']
                    if node['nodeType'] == 'FunctionDefinition' and node['name'] == 'initialize')
    if [modifier['modifierName']['name'] for modifier in initializer['modifiers']] != ['onlyCapitalLedger']:
        raise SystemExit('Unexpected commitment-index initializer authority')
    source.check(source.body(index, 'initialize'),
                 "{ require(nextBatch == 0, 'Commitment index initialized'); nextBatch = 1; }")
    source.check(source.body(index, 'initCohorts')['statements'][0],
                 "require(nextBatch == 1 && lastPositionId == 0, 'Commitment imports already initialized')")
    source.check(source.body(index, 'initCohorts')['statements'][1],
                 "require(currentId != 0 && currentId < nextId, 'Invalid imported cohorts')")
    source.check(source.body(index, 'importPosition')['statements'][1],
                 "require(batch == 0 || batch == currentBatch || batch == nextBatch, 'Unknown imported cohort')")
    source.check(source.body(index, 'split')['statements'][5], 'uint96 batch = source.batch')
    source.check(source.body(index, '_currentRoot'), '{ return currentBatch == 0 ? 0 : roots[currentBatch]; }')
    print('Checked cohort selector assignments, root writes and all tree-helper batch operands')


def replay(solc, lean, work):
    ready = runpy.run_path(str(INV / 'ReadyExecution/replay.py'))
    inv = ready['inv']
    prove = ready['prove']
    for tool, version in ((lean, 'version 4.36.0,'), (solc, '0.8.39+commit.ce47f2c8.')):
        if version not in subprocess.check_output([tool, '--version'], text=True):
            raise SystemExit(f'Expected {tool} version {version}')

    # The parent runner binds the public call, the purchase getter, preview
    # comparisons, the index storage layout and the ordered tree operations.
    with patch.dict(prove.__globals__, {'BASELINE': BASE}), patch.object(inv, 'BASELINE', BASE):
        prove(solc, lean, work)
        with patch.object(inv, 'pinned', prove.__globals__['pinned']):
            source = inv.Projection(*inv.production(solc))
        # Main has no module deployers. The pool creates a fresh index clone bound to the new
        # ledger, and the ledger's one-time initialize calls the index initializer once.
        pool = prove.__globals__['pinned']('solidity/' + inv.BASE + 'SecurityPool.sol').decode()
        create = ' '.join(pool.split('function _createCapital(', 1)[1].split('\n\t}', 1)[0].split())
        if pool.count('function _createCapital(') != 1 or create.count('capital.initialize(') != 1 or (
            'capital.initialize(SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create('
            'commitmentIndexImplementation, bindings)),'
        ) not in create or 'bytes memory bindings = abi.encode(address(capital));' not in create:
            raise SystemExit('Expected commitment-index initialization on a freshly created clone')
        ledger = ' '.join(source.source(source.body('CapitalLedger', 'initialize')).split())
        if ledger.count('index.initialize();') != 1 or (
            "require(address(commitmentIndex) == address(0), 'Capital already initialized');") not in ledger:
            raise SystemExit('Expected one ledger-side commitment-index initialization')
    statements = source.body('CommitmentIndex', 'retire')['statements']
    for actual, expected in zip(statements[:5], (
        'RetirementPreview memory preview = previewRetirement(id, acceptedPrice, demand)',
        'if (preview.status == RetirementStatus.NotRetiring) return result',
        '_touch(id)', '_promote()',
        'if (preview.status != RetirementStatus.Ready) return result',
    ), strict=True):
        source.check(actual, expected)
    checks = ready['ready']
    audit_cohorts(source, checks.load_checker('service_check', 'Service').walk,
                  checks.load_checker('writer_check', 'WriterHistory').root_target)
    env = dict(os.environ, LEAN_PATH=str(work))
    for module in (INV.parent / 'inv27/Current/Inv27Current', INV / 'RetirementAccounting/RequestReturn',
                   HERE / 'Dispatch', HERE / 'Cohorts', HERE / 'RequestOwner'):
        subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                        '-o', work / (module.name + '.olean'), module.with_suffix('.lean')], check=True, env=env)
    actual = subprocess.check_output([lean, '-DwarningAsError=true', HERE / 'Audit.lean'], env=env, text=True)
    if actual != (HERE / 'axioms.txt').read_text():
        raise SystemExit('Unexpected axiom report:\n' + actual)
    print(actual, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--lean', required=True, type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv09-request-owner-') as scratch:
        try:
            replay(args.solc.resolve(), args.lean.resolve(), Path(scratch))
        except subprocess.CalledProcessError as error:
            raise SystemExit(error.output or str(error)) from error
