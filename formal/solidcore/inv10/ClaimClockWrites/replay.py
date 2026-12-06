"""Audit the index writer set and rebuild the INV-10 claim and receiver proofs."""

import argparse
import json
import os
from pathlib import Path
import runpy
from tempfile import TemporaryDirectory
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

HERE = Path(__file__).resolve().parent
INV = HERE.parent
REPO = INV.parents[2]
BASELINE = 'dd318d11d20ccd065e0eaa6cbf517293e10a4b02'


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def project(source, solc):
    contracts = [source.INDEX, source.LIFECYCLE, source.LEDGER]
    request = {
        'language': 'Solidity',
        'sources': {f'{source.BASE}{name}.sol': {'urls': [f'{source.BASE}{name}.sol']} for name in contracts},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(source.run([solc, '--base-path', '.', '--standard-json'], REPO / 'solidity',
                                   input=json.dumps(request).encode()))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    source.require(not errors, '\n'.join(errors))
    contents = {entry['id']: (REPO / 'solidity' / name).read_bytes() for name, entry in output['sources'].items()}
    contracts = {n['name']: n for unit in output['sources'].values() for n in unit['ast']['nodes']
                 if n['nodeType'] == 'ContractDefinition'}

    def code(node):
        start, length, unit = map(int, node['src'].split(':'))
        return ' '.join(contents[unit][start:start + length].decode().split())

    def member(contract, name):
        declaration, = (n for n in contracts[contract]['nodes'] if n.get('name') == name)
        return declaration

    def check(node, expected):
        source.require(code(node) == expected, f'Unexpected source: {code(node)}')

    fields = {member(source.INDEX, name)['id']: name for name in ('lastPositionId', 'liquidationPenalties')}
    fields[member(source.TREE, 'positions')['id']] = 'positions'
    field, = (n for n in member(source.TREE, 'Position')['members'] if n['name'] == 'node')
    fields[field['id']] = 'node'
    penalty = member(source.INDEX, 'LiquidationPenalty')
    for field in penalty['members']:
        fields[field['id']] = field['name']
    writes = {name: [] for name in fields.values()}
    for contract in contracts.values():
        for fn in contract['nodes']:
            if fn['nodeType'] != 'FunctionDefinition':
                continue
            for n in walk(fn.get('body')):
                if n['nodeType'] == 'Assignment':
                    target = n['leftHandSide']
                elif n['nodeType'] == 'UnaryOperation' and n['operator'] in ('delete', '++', '--'):
                    target = n['subExpression']
                else:
                    continue
                parts = target['components'] if target['nodeType'] == 'TupleExpression' else [target]
                for part in parts:
                    if part is None:
                        continue
                    while part['nodeType'] == 'IndexAccess':
                        part = part['baseExpression']
                    name = fields.get(part.get('referencedDeclaration'))
                    if name:
                        writes[name].append((fn['name'], code(n)))
    expected = {
        'lastPositionId': [('_create', '++lastPositionId')],
        'positions': [('_create', 'positions[id] = Position({owner: owner, batch: batch, node: node, '
                      'retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch})')],
        'liquidationPenalties': [('moveRepairAuctionShare', 'delete liquidationPenalties[receiverId]'),
                                 ('takeover', 'liquidationPenalties[id] = LiquidationPenalty('
                                  'observationTimes[observation], penaltyPaid + takeoverReward)')],
        'node': [], 'started': [], 'paidAttoRep': [],
    }
    source.require(writes == expected, f'Allocation or liquidation penalty writer set changed: {writes}')
    create = member(source.INDEX, '_create')['body']['statements']
    check(create[1], "require(lastPositionId != type(uint96).max, 'Commitment IDs exhausted')")
    check(create[2], 'id = ++lastPositionId')
    check(create[3], 'uint256 node = ++lastNode')
    observation = member(source.INDEX, '_distressObservation')['body']['statements']
    check(observation[0], 'uint256 cursor = positions[id].node')
    check(observation[2], 'if (cursor == 0 || leaf.commitment == 0 || leaf.retired || leaf.price >= observedPrice) return 0')
    takeover = member(source.INDEX, 'takeover')['body']['statements']
    check(takeover[0], 'uint64 observation = _distressObservation(id)')
    check(takeover[1], "require(observation != 0, 'Adverse observation missing')")

    def expression(n):
        kind = n['nodeType']
        if kind == 'TupleExpression' and len(n['components']) == 1:
            return expression(n['components'][0])
        if kind == 'Identifier' and n['name'] in ('commitment', 'maxPrice', 'liquidationPrice'):
            return n['name']
        if kind == 'Literal' and n['value'] == '0':
            return '0'
        if kind == 'FunctionCall' and n['expression'].get('referencedDeclaration') == member(source.STATE, 'isPriceValid')['id']:
            check(n, 'isPriceValid()')
            return 'decide (now < expiry)'
        if kind == 'BinaryOperation':
            op = n['operator']
            left, right = expression(n['leftExpression']), expression(n['rightExpression'])
            if op in ('&&', '||', '=='):
                return f'({left} {op} {right})'
            if op == '>=':
                return f'decide ({left} >= {right})'
        raise SystemExit('Unhandled guard expression: ' + code(n))

    check(member(source.STATE, 'isPriceValid')['body'], '{ return block.timestamp < priceValidUntil; }')
    transfer = member(source.LIFECYCLE, '_transferTakeoverPosition')['body']['statements']
    check(transfer[-1], '_replaceAndClear(receiverId, receiverPrincipalAttoRep, receiverCommitmentAttoEth, maxPrice)')
    check(member(source.INDEX, 'clearLiquidation')['body'],
          '{ positions[id].healthyMutationEpoch = healthObservationEpoch; }')
    guards = []
    for contract, name in ((source.LIFECYCLE, '_replaceAndClear'), (source.LEDGER, '_replace')):
        # The ledger computes its threshold first. Both writers have this tail.
        replace, branch = member(contract, name)['body']['statements'][-2:]
        check(replace, 'commitmentIndex.replace(id, rep, commitment, maxPrice)')
        check(branch['trueBody'], 'commitmentIndex.clearLiquidation(id)')
        source.require('falseBody' not in branch, 'Unexpected replacement else branch')
        guards.append(expression(branch['condition']))
    source.require(guards[0] == guards[1], 'Replacement guards differ')
    print('Checked allocation, node-binding and penalty writers; lowered both replacement guards.', flush=True)
    return ('namespace Inv10.ClaimClockWrites\n'
            'def replaceClears (commitment maxPrice liquidationPrice now expiry : Nat) : Bool :=\n  '
            + guards[0] + '\nend Inv10.ClaimClockWrites\n')


def replay(solc, lean, work):
    comparison = runpy.run_path(str(INV / 'ClaimComparison/replay.py'))
    settlement = comparison['settlement']
    source = comparison['source']
    settlement.BASELINE = settlement.tree_clock.claim.BASELINE = source.BASELINE = BASELINE
    source.require('0.8.35+commit.47b9dedd.' in source.run([solc, '--version'], text=True), 'Expected solc 0.8.35')
    source.require('611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9' in source.run([lean, '--version'], text=True),
                   'Expected Lean 4.36.0')
    (work / 'Inv10Source.lean').write_text(source.source_projection(solc))
    comparison['check_public'](solc)
    (work / 'ClockGuards.lean').write_text(project(source, solc))
    modules = [work / 'Inv10Source.lean', work / 'ClockGuards.lean']
    for name in (*settlement.DEPENDENCIES, 'FirstObservation/First.lean', 'BirthWrites/BirthWrites.lean',
                 'ClaimComparison/ClaimComparison.lean', 'ReceiverHistory/ReceiverHistory.lean'):
        path = INV / name
        expected = source.run(['git', 'cat-file', 'blob', f'{BASELINE}:{path.relative_to(REPO)}'])
        source.require(PR3.matches(path, expected, path.read_bytes(), REPO), f'Imported proof drift: {path}')
        modules.append(path)
    env = dict(os.environ, LEAN_PATH=str(work))
    for module in [*modules, HERE / 'ClaimClockWrites.lean']:
        source.run([lean, '-DwarningAsError=true', '--root=' + str(module.parent),
                    '-o', work / module.with_suffix('.olean').name, module], env=env, text=True)
    audit = source.run([lean, '-DwarningAsError=true', HERE / 'Audit.lean'], env=env, text=True)
    source.require(audit == (HERE / 'axioms.txt').read_text(), 'Unexpected theorem axiom report:\n' + audit)
    print(audit, end='')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', required=True, type=Path)
    parser.add_argument('--lean', required=True, type=Path)
    args = parser.parse_args()
    with TemporaryDirectory(prefix='inv10-claim-clock-') as scratch:
        replay(args.solc.resolve(), args.lean.resolve(), Path(scratch))
