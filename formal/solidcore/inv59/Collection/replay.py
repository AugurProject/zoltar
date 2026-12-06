#!/usr/bin/env python3
"""Bind and replay only the INV-59 fee collection extension."""

import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
# Load compiler/AST utilities without importing or replaying the parent proof.
parent = runpy.run_path(str(HERE.parent / 'replay.py'))
Source, compile_sources, nodes, require, run = (
    parent[name] for name in ('Source', 'compile_sources', 'nodes', 'require', 'run')
)

SETTLEMENT = 'SecurityPoolSettlement'
SERVICES = 'SecurityPoolServices'
BOOK = 'SecurityPoolSettlementBook'
CAPITAL = 'SecurityPoolCapitalLedger'
ROOT = 'SecurityPool'
COORDINATOR = 'SecurityPoolForkCoordinator'

# One row per direct caller. setFeesEnabled has two consumers. The stop
# branch calls it before checkpointUniverse, which reads the book again.
CALLERS = {
    'mint': (SERVICES, ('mintQuestionSettlement',)),
    'redeem': (SERVICES, ('redeemQuestionSettlement',)),
    'checkpointQuestion': (SERVICES, ('checkpointQuestionSettlement',)),
    'replaceFeeStream': (SERVICES, ('checkpointQuestionSettlement',)),
    'scheduleFinality': (SERVICES, ('onQuestionFinalityChanged',)),
    'checkpointUniverse': (SERVICES, ('checkpointCapitalFees',)),
    'setFeesEnabled': (SERVICES, ('activateFees', 'checkpointCapitalFees')),
    'sealUniverse': (COORDINATOR, ('_freeze',)),
}

# Include the concrete book storage operations, snapshot field preservation,
# authorization, registration and canonical address wiring.
MEMBERS = {
    SETTLEMENT: ('_collectFees', *CALLERS, '_snapshot', '_question', '_bookId',
                 'registerQuestion', 'initialize', 'onlySecurityPool', 'onlyForkAuthority',
                 'services', 'universes', 'createChildUniverse'),
    SERVICES: ('_creditUniverse', '_creditSnapshot', '_creditTimedFees', 'onlySecurityPool',
               *(dict.fromkeys(fn for (owner, names) in CALLERS.values() if owner == SERVICES
                               for fn in names))),
    BOOK: ('totals', 'collectFees', 'scheduleFinality', 'sealForFork', '_liveQuestion',
           '_replaceFeeStream', '_storeQuestion', 'onlySecurityPool'),
    'SecurityPoolSettlementPricing': ('_book', '_chargeFees', '_escrowFees'),
    CAPITAL: ('onlyServices', 'initialize', 'creditDeferredTimedFees', 'fundDeferredResolutionFees',
              '_creditEarnings', '_checkpointAccounting', 'freeze'),
    'SecurityPoolCapitalState': ('universeId',),
    ROOT: ('prepareNext', 'prepareForkChild', '_createCapital', 'capitalLedger', 'addQuestion', '_registerPool',
           'registerChildQuestionLedger', '_pool', 'mintQuestionSettlement', 'redeemQuestionSettlement',
           'checkpointQuestionSettlement', 'refreshQuestionSettlement', 'onQuestionFinalityChanged'),
    COORDINATOR: ('_freeze',),
    'SecurityPoolFactory': ('deploySecurityPoolQuestionLedger',),
    'QuestionLedger': ('universeId',),
}

DROP = 'if (fees != 0) _creditTimedFees(capital, fees);'
CREDIT = (SERVICES, '_creditUniverse')


def digest(text):
    return hashlib.sha256(text.encode()).hexdigest()


def member_texts(source):
    return {(contract, name): source.text(source.member(contract, name))
            for contract, names in MEMBERS.items() for name in names}


def production_source(sources, output):
    source = Source(sources, output)
    source.test_ids = {str(entry['id']) for path, entry in output['sources'].items()
                       if path.startswith('contracts/test/')}
    return source


def callers(source, contract, function):
    target = source.member(contract, function)['id']
    found = Counter()
    for owner, declaration in source.contracts.items():
        if declaration['src'].rsplit(':', 1)[1] in source.test_ids:
            continue
        for member in declaration['nodes']:
            for node in nodes(member):
                if node.get('referencedDeclaration') == target:
                    found[owner, member.get('name')] += 1
    return found


def validate(source, fingerprints):
    actual = member_texts(source)
    mismatches = [key for key, text in actual.items()
                  if fingerprints.get('.'.join(key)) != digest(text)]
    require(not mismatches, f'Unexpected production declarations: {mismatches}')
    require(len(fingerprints) == len(actual), 'Unexpected declaration fingerprint count')
    require(callers(source, SETTLEMENT, '_collectFees') ==
            Counter((SETTLEMENT, name) for name in CALLERS), 'Unexpected _collectFees caller census')
    for route, (owner, expected) in CALLERS.items():
        reached = callers(source, SETTLEMENT, route)
        require(reached == Counter((owner, name) for name in expected),
                f'Unexpected consumers for {route}: {reached}')
        print(f'{SETTLEMENT}.{route} <- {owner}.{" / ".join(expected)}')
    require(callers(source, SERVICES, '_creditTimedFees') ==
            Counter({CREDIT: 1}), 'Unexpected timed credit caller census')
    return actual


def compile_mutant(solc, sources, production):
    path = 'contracts/statoblast/SecurityPoolServices.sol'
    original = sources[path]
    require(original.count(DROP) == 1, 'Expected exactly one timed credit to remove')
    altered = {**sources, path: original.replace(DROP, '')}
    request = {
        'language': 'Solidity',
        'sources': {name: {'content': text} for name, text in altered.items()},
        'settings': {'outputSelection': {
            '*': {'': ['ast']},
            path: {'*': ['evm.methodIdentifiers']},
        }},
    }
    output = json.loads(run(solc, '--standard-json', input=json.dumps(request).encode()))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    mutant = production_source(altered, output)
    expected = {**production, CREDIT: production[CREDIT].replace(DROP, '')}
    require(member_texts(mutant) == expected, 'Unexpected mutation footprint')
    require(not callers(mutant, SERVICES, '_creditTimedFees'), 'Mutant still calls the credit')
    return mutant


def projection(source):
    credit_callers = callers(source, SERVICES, '_creditTimedFees')
    timed_routes = [route for route in CALLERS if route not in ('sealUniverse', 'scheduleFinality')]
    routes = '\n'.join([
        *(f'abbrev {route} := timed' for route in timed_routes),
        'abbrev scheduleFinality := finality',
        '',
        'inductive TimedCaller where',
        *(f'  | {route}' for route in timed_routes),
        '',
        'def runTimedCaller : TimedCaller → (Nat → Nat) → Nat → Cash → Option (Cash × List Credit)',
        *(f'  | .{route} => {route}' for route in timed_routes),
    ])
    credit = 'credit owner .timed amount s' if credit_callers else 'some (s, [])'
    return ((HERE / 'Source.lean.in').read_text()
            .replace('@TIMED_CREDIT@', credit)
            .replace('@CREDIT_PARAMETERS@', 'owner amount' if credit_callers else '_owner _amount')
            .replace('@ROUTES@', routes))


def lean_run(lean, work, *args, check=True):
    result = subprocess.run([lean, *args], cwd=work, env=dict(os.environ, LEAN_PATH=str(work)),
                            capture_output=True, text=True)
    if check:
        require(result.returncode == 0, result.stdout + result.stderr)
        require(not result.stderr and 'warning:' not in result.stdout, result.stderr or result.stdout)
        print(result.stdout, end='')
        for axioms in re.findall(r'depends on axioms: \[(.*?)\]', result.stdout):
            require(set(axioms.split(', ')) <= {'propext', 'Classical.choice', 'Quot.sound'},
                    f'Unexpected axioms: {axioms}')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc-0.8.35')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    require((parent['REPO'] / 'node_modules').is_dir(), 'Run bun install --frozen-lockfile first')
    solc, lean = (shutil.which(path) for path in (args.solc, args.lean))
    require(solc and lean, 'Supply solc 0.8.35 and Lean 4.36.0')
    require(b'version 4.36.0' in run(lean, '--version'), 'Expected Lean 4.36.0')
    sources, output = compile_sources(solc)
    source = production_source(sources, output)
    production = validate(source, json.loads((HERE / 'declarations.json').read_text()))
    mutant = compile_mutant(solc, sources, production)
    with TemporaryDirectory(prefix='inv59-collection-') as directory:
        work = Path(directory)
        for name in ('Collection.lean', 'Proof.lean', 'DroppedCredit.lean'):
            shutil.copyfile(HERE / name, work / name)
        lean_run(lean, work, '-o', 'Collection.olean', 'Collection.lean')
        (work / 'Source.lean').write_text(projection(source))
        lean_run(lean, work, '-o', 'Source.olean', 'Source.lean')
        lean_run(lean, work, 'Proof.lean')
        (work / 'Source.lean').write_text(projection(mutant))
        lean_run(lean, work, '-o', 'Source.olean', 'Source.lean')
        lean_run(lean, work, 'DroppedCredit.lean')
        result = lean_run(lean, work, 'Proof.lean', check=False)
        require(result.returncode != 0 and 'credit_success' in result.stdout,
                'Production proof unexpectedly accepted the dropped credit or failed elsewhere')
        print('Dropped timed credit: Lean counterexample checked and production proof rejected')


if __name__ == '__main__':
    main()
