#!/usr/bin/env python3
"""Check the current economic writer census and the focused history proof."""

import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
SERVICE = HERE.parent / 'Service'


def load_service():
    spec = importlib.util.spec_from_file_location('inv09_service_check', SERVICE / 'check.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def root_target(node):
    """Peel indexed lvalues without counting reads from their indices."""
    while node['nodeType'] == 'IndexAccess':
        node = node['baseExpression']
    return node.get('referencedDeclaration')


def audit_writes(projection, walk):
    contracts = [node for source in projection.sources.values() for node in source['ast']['nodes']
                 if node['nodeType'] == 'ContractDefinition']
    named = {node['name']: node for node in contracts}
    tree = named['SecurityPoolCommitmentTree']['nodes']
    ledger = named['SecurityPoolCapitalLedger']['nodes']
    state = named['SecurityPoolCapitalState']['nodes']
    expected = {
        'rep': {'CommitmentTree._refresh', 'CommitmentIndex.replace', 'CommitmentIndex.split',
                'CommitmentIndex.moveRepairAuctionShare', 'CommitmentIndex.transferTo'},
        'commitment': {'CommitmentTree._refresh', 'CommitmentIndex.replace', 'CommitmentIndex.split',
                       'CommitmentIndex.moveRepairAuctionShare', 'CommitmentIndex.transferTo',
                       'CommitmentIndex.retire'},
        'price': {'CommitmentTree._refresh', 'CommitmentIndex.replace', 'CommitmentIndex.split',
                  'CommitmentIndex.moveRepairAuctionShare', 'CommitmentIndex.transferTo'},
        'positionId': {'CommitmentTree._refresh'},
        'retired': {'CommitmentIndex.retire'},
        'node': set(),
        'nodes': {'CommitmentIndex._create'},
        'positions': {'CommitmentIndex._create'},
        'lastPositionId': {'CommitmentIndex._create'},
        'commitmentIndex': {'CapitalLedger.initialize'},
        'repairAuctionCohort': {'CapitalRepairAuctionDelegate.install'},
        'cohortPositionId': set(),
        'remainingLots': {'CapitalRepairAuctionDelegate.claimBid'},
        'repPerLot': set(),
        'commitmentPerLot': set(),
    }
    declarations = tree + ledger + state + named['SecurityPoolCommitmentIndex']['nodes']
    ids = {node['id']: node['name'] for node in declarations
           if node['nodeType'] == 'VariableDeclaration' and node['name'] in expected}
    for node in tree + state:
        if node['nodeType'] == 'StructDefinition' and node['name'] in (
                'Node', 'Position', 'RepairAuctionCohort'):
            for member in node['members']:
                field = member['name']
                if node['name'] == 'RepairAuctionCohort' and field == 'positionId':
                    field = 'cohortPositionId'
                if field in expected:
                    ids[member['id']] = field
    if set(ids.values()) != set(expected) or len(ids) != len(expected):
        raise SystemExit('Economic writer declarations changed')
    # On main the ledger multiplier is clone-bound code word 4, not storage: it has no writer.
    bases = set(named['SecurityPoolCapitalLedger']['linearizedBaseContracts'])
    if any(node['nodeType'] == 'VariableDeclaration' and node['name'] == 'securityMultiplierBps'
           for contract in contracts if contract['id'] in bases for node in contract['nodes']):
        raise SystemExit('Ledger multiplier became a state variable')
    getters = [node for node in ledger if node['nodeType'] == 'FunctionDefinition'
               and node['name'] == 'securityMultiplierBps']
    statements = getters[0]['body']['statements'] if len(getters) == 1 else []
    word = statements[0].get('expression') if len(statements) == 1 else None
    if (word is None or word['nodeType'] != 'FunctionCall'
            or word['expression'].get('memberName') != 'word'
            or word['expression']['expression'].get('name') != 'SecurityPoolBoundClones'
            or [arg.get('value', arg.get('name')) for arg in word['arguments']]
            != ['4', 'CAPITAL_BINDING_WORDS']):
        raise SystemExit('Ledger multiplier is not clone-bound word 4')
    actual = {field: set() for field in expected}
    for contract in contracts:
        for function in contract['nodes']:
            if function['nodeType'] != 'FunctionDefinition':
                continue
            owner = contract['name'].removeprefix('SecurityPool')
            name = function['name'] or function['kind']
            for node in walk(function.get('body')):
                if node['nodeType'] == 'Assignment':
                    target = node['leftHandSide']
                elif node['nodeType'] == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                    target = node['subExpression']
                else:
                    continue
                targets = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
                for part in targets:
                    field = ids.get(root_target(part)) if part is not None else None
                    if field is not None:
                        actual[field].add(f'{owner}.{name}')
    for field in expected:
        if actual[field] != expected[field]:
            raise SystemExit(f'Unexpected {field} writers: {sorted(actual[field])}')
    print('Checked price, balance, position identity, cohort and multiplier writer census')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    parser.add_argument('--imports', type=Path, required=True)
    args = parser.parse_args()
    solc, lean, imports = args.solc.resolve(), args.lean.resolve(), args.imports.resolve()
    service = load_service()
    inv09 = service.inv09
    if b'Version: 0.8.39+' not in inv09.run(solc, '--version'):
        raise SystemExit('Expected native solc 0.8.39')
    if b'version 4.36.0,' not in inv09.run(lean, '--version'):
        raise SystemExit('Expected Lean 4.36.0')
    projection = inv09.Projection(*inv09.production(solc))
    deployment = [inv09.BASE + name + '.sol' for name in ('SecurityPool', 'SecurityPoolBoundClones', 'CreationCodeStorage')]
    for name in [*projection.sources, *deployment]:
        path = 'solidity/' + inv09.physical(name)
        if (inv09.REPO / path).read_bytes() != inv09.run(
                'git', 'cat-file', 'blob', f'{BASELINE}:{path}', cwd=inv09.REPO):
            raise SystemExit(f'Writer source drift: {path}')
    service_source = service.audit(projection)
    audit_writes(projection, service.walk)
    with TemporaryDirectory(prefix='inv09-writer-history-') as scratch:
        build = Path(scratch)
        env = dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (build, imports))))

        def check(module, output=False):
            flags = ['-o', str(build / module.with_suffix('.olean').name)] if output else []
            subprocess.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                            *flags, module], env=env, check=True)

        if not (imports / 'ServiceCompletion.olean').is_file():
            if not (imports / 'Completion.olean').is_file():
                raise SystemExit(f'Missing checked ServiceCompletion.olean or Completion.olean in {imports}')
            source = build / 'ServiceSource.lean'
            source.write_text(service_source)
            check(source, output=True)
            check(SERVICE / 'ServiceCompletion.lean', output=True)
        check(HERE / 'WriterHistory.lean', output=True)
        audit = build / 'Axioms.lean'
        audit.write_text('import WriterHistory\n'
                         '#print axioms Inv09.WriterHistory.History.incomingKey\n'
                         '#print axioms Inv09.WriterHistory.successful_service_preserves_demand_from_history\n')
        check(audit)


if __name__ == '__main__':
    main()
