"""Rebind canonical clock and position writers and replay the winning-claim proofs."""

import argparse
import json
import os
from pathlib import Path
import runpy
import subprocess
from tempfile import TemporaryDirectory
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
INV = HERE.parent
ROOT = INV.parents[2]
BASE = '019f9fc495821e9f28599f1877b0b1dece7f4682'


def census(solc, walk):
    base = 'contracts/statoblast/'
    names = ('SecurityPoolCapitalLedger', 'SecurityPoolCapitalRepairAuctionDelegate',
             'SecurityPoolCapitalLifecycleDelegate', 'SecurityPoolCommitmentIndex')
    inputs = [base + n + '.sol' for n in names]
    request = {'language': 'Solidity', 'sources': {p: {'urls': [p]} for p in inputs},
               'settings': {'outputSelection': {'*': {'': ['ast']}}}}
    output = json.loads(subprocess.check_output([solc, '--base-path', '.', '--standard-json'],
                         cwd=ROOT / 'solidity', input=json.dumps(request).encode()))
    errors = [e['formattedMessage'] for e in output.get('errors', []) if e['severity'] == 'error']
    if errors:
        raise SystemExit('\n'.join(errors))
    source = {unit['id']: (ROOT / 'solidity' / path).read_bytes() for path, unit in output['sources'].items()}
    contracts = [n for unit in output['sources'].values() for n in unit['ast']['nodes']
                 if n['nodeType'] == 'ContractDefinition']
    state = {'repairAuctionCohort', 'owners', 'lastPositionId', 'positions', 'nodes',
             'auctionStartFloors', 'liquidationPenalties', 'healthObservationEpoch', 'observationTimes',
             'observedPrice', 'distressRestart', 'liquidationPrice', 'priceValidUntil', 'importing'}
    members = {'Owner': {'positionId'}, 'OwnerState': {'account'}, 'Position': {'node', 'healthyMutationEpoch'},
               'Node': {'healthEpoch'}, 'RepairAuctionCohort': {'positionId', 'remainingLots', 'repPerLot', 'commitmentPerLot'}}
    fields = {}
    for c in contracts:
        for d in c['nodes']:
            if d['nodeType'] == 'VariableDeclaration' and d['name'] in state:
                fields[d['id']] = d['name']
            if d['nodeType'] == 'StructDefinition' and d['name'] in members:
                for m in d['members']:
                    if m['name'] in members[d['name']]:
                        fields[m['id']] = d['name'] + '.' + m['name']
    rows = []
    for c in contracts:
        for fn in c['nodes']:
            if fn['nodeType'] not in ('FunctionDefinition', 'ModifierDefinition'):
                continue
            for n in walk(fn.get('body')):
                if n['nodeType'] == 'Assignment':
                    target = n['leftHandSide']
                elif n['nodeType'] == 'UnaryOperation' and n['operator'] in ('++', '--', 'delete'):
                    target = n['subExpression']
                else:
                    continue
                for part in target['components'] if target['nodeType'] == 'TupleExpression' else [target]:
                    if not part:
                        continue
                    while part['nodeType'] == 'IndexAccess':
                        part = part['baseExpression']
                    field = fields.get(part.get('referencedDeclaration'))
                    if field:
                        offset, size, file_id = map(int, n['src'].split(':'))
                        code = ' '.join(source[file_id][offset:offset+size].decode().split())
                        rows.append(f'{c["name"]}.{fn["name"]} {field} | {code}')
    return '\n'.join(sorted(rows)) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', type=Path, required=True)
    parser.add_argument('--lean', type=Path, required=True)
    args = parser.parse_args()
    inherited = runpy.run_path(str(INV / 'ClaimClockWrites/replay.py'))
    found = census(args.solc.resolve(), inherited['walk'])
    if found != (HERE / 'writers.txt').read_text():
        raise SystemExit('Clock writer census changed:\n' + found)
    print(f'Checked {len(found.splitlines())} clock and owner writer sites', flush=True)
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        with patch.dict(inherited['replay'].__globals__, BASELINE=BASE):
            inherited['replay'](args.solc.resolve(), args.lean.resolve(), work)
        out = subprocess.check_output([args.lean.resolve(), '-DwarningAsError=true', HERE / 'CanonicalClaim.lean'],
                                      env=dict(os.environ, LEAN_PATH=str(work)), text=True)
        if out != (HERE / 'axioms.txt').read_text():
            raise SystemExit('Unexpected theorem axiom report:\n' + out)
        print(out, end='')


if __name__ == '__main__':
    main()
