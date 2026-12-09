"""Check the current Solidity binding and kernel-check the INV-23 theorems."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
CONTRACTS = 'solidity/contracts/statoblast'
SOURCES = {
    name: f'{CONTRACTS}/{name}.sol'
    for name in (
        'BinaryOutcomes', 'EscalationGame', 'EscalationGameCalculations',
        'EscalationGameCarry', 'EscalationGameDepositDelegate', 'EscalationGameMath',
        'EscalationGameState',
    )
}
SOURCES['IEscalationGameDepositContext'] = f'{CONTRACTS}/interfaces/IEscalationGameDelegateContexts.sol'
SOURCES['EscalationGameFactory'] = f'{CONTRACTS}/factories/EscalationGameFactory.sol'
CATALOG = 'docs/reference/invariants.html'
ORACLE = f'{CONTRACTS}/openOracle'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def pinned(path):
    expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=REPO)
    actual = (REPO / path).read_bytes()
    require(actual == expected, f'{path} changed since {BASELINE}; review the model correspondence')
    return actual.decode()


def required_property(html):
    entries = re.findall(r'<details\b[^>]*\bid="inv-23"[^>]*>(.*?)</details>', html, re.S)
    require(len(entries) == 1, 'Expected one INV-23 catalogue entry')
    claims = re.findall(r'<div class="invariant-property">(.*?)</div>', entries[0], re.S)
    require(len(claims) == 1, 'Expected one INV-23 required property')
    return ' '.join(claims[0].split())


def nodes(value):
    if isinstance(value, dict):
        if 'nodeType' in value:
            yield value
        for child in value.values():
            yield from nodes(child)
    elif isinstance(value, list):
        for child in value:
            yield from nodes(child)


def compile_binding(solc):
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8' in version, 'Expected solc 0.8.39+commit.ce47f2c8')
    baseline = subprocess.check_output(['git', 'show', f'{BASELINE}:{CATALOG}'], cwd=REPO, text=True)
    require(required_property((REPO / CATALOG).read_text()) == required_property(baseline),
            'INV-23 required property changed')
    # Compile under the main compiler profile (solidity/ts/compile.ts): OpenOracle and the
    # imported WETH9/Multicall3 sources are compiled at the main 0.8.39 pragma in memory.
    sys.path.insert(0, str(HERE.parent / 'shared'))
    from main_sources import main_compiler_sources
    profile = main_compiler_sources(REPO / 'solidity')
    request = {
        'language': 'Solidity',
        'sources': {'solidity/' + key: {'content': value} for key, value in profile.items()
                    if not key.startswith('@')},
        'settings': {
            'remappings': [f'@openzeppelin/contracts/={ORACLE}/openzeppelin/contracts/'],
            'outputSelection': {'*': {'': ['ast']}},
        },
    }
    result = json.loads(subprocess.check_output(
        [solc, '--base-path', '.', '--standard-json'], input=json.dumps(request), text=True, cwd=REPO,
    ))
    errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    # Pin every file in the import closure of the bound sources to the baseline blob.
    imports = {path: [node['absolutePath'] for node in unit['ast']['nodes']
                      if node['nodeType'] == 'ImportDirective']
               for path, unit in result['sources'].items()}
    closure, pending = set(), list(SOURCES.values())
    while pending:
        path = pending.pop()
        if path not in closure:
            closure.add(path)
            pending.extend(imports[path])
    for path in sorted(closure):
        pinned(path)
    return {
        name: next(item for item in result['sources'][path]['ast']['nodes']
                   if item['nodeType'] == 'ContractDefinition' and item['name'] == name)
        for name, path in SOURCES.items()
    }


def declaration(contract, name):
    return next(node for node in contract['nodes'] if node.get('name') == name)


def bound_call(caller, callee):
    require(any(
        node['nodeType'] == 'FunctionCall'
        and node['expression'].get('referencedDeclaration') == callee['id']
        for node in nodes(caller)
    ), f"Missing bound call {caller['name']} -> {callee['name']}")


def check_binding(solc):
    contracts = compile_binding(solc)
    enum = declaration(contracts['BinaryOutcomes'], 'BinaryOutcome')
    require([member['name'] for member in enum['members']] == ['Invalid', 'Yes', 'No', 'None'],
            'Outcome enum order changed')

    calculations = contracts['EscalationGameCalculations']
    verifier = contracts['EscalationGameMath']
    game = contracts['EscalationGame']
    delegate = contracts['EscalationGameDepositDelegate']
    require(calculations['id'] in game['linearizedBaseContracts'], 'Game no longer inherits calculations')
    balances = declaration(calculations, 'getOutcomeBalancesAttoRep')
    for wrapper, pure in (
        ('getQuestionResolution', 'resolveQuestion'),
        ('hasReachedNonDecision', 'hasReachedNonDecision'),
        ('getBindingCapitalAttoRep', 'medianBalanceAttoRep'),
    ):
        caller = declaration(calculations, wrapper)
        bound_call(caller, balances)
        bound_call(caller, declaration(verifier, pure))
    bound_call(declaration(calculations, 'getQuestionResolution'),
               declaration(calculations, 'totalCostAttoRep'))
    for caller, callee in (
        ('resolveQuestion', '_countBalancesAtLeast'),
        ('resolveQuestion', '_getStrictLeaderOrNone'),
        ('hasReachedNonDecision', '_countBalancesAtLeast'),
    ):
        bound_call(declaration(verifier, caller), declaration(verifier, callee))
    bound_call(declaration(delegate, '_appendDeposit'), declaration(delegate, '_refreshCurveCrossing'))
    # A continuation installs all three inherited balances in one call, then refreshes once.
    initialize = declaration(delegate, 'initializeForkCarry')
    bound_call(initialize, declaration(delegate, '_refreshCurveCrossing'))
    bound_call(declaration(delegate, '_refreshCurveCrossing'),
               declaration(contracts['IEscalationGameDepositContext'], 'getBindingCapitalAttoRep'))
    carry = declaration(contracts['EscalationGameCarry'], 'initializeForkCarry')
    bound_call(carry, declaration(contracts['EscalationGameState'], '_delegateDepositCall'))
    require(any(node.get('referencedDeclaration') == initialize['id'] for node in nodes(carry)),
            'Carry wrapper no longer encodes the bound delegate initializer')
    print('PASS: pinned INV-23 catalogue, typed ordinary-game calls and outcome labels', flush=True)


def check_proof(lean):
    version = subprocess.check_output([lean, '--version'], text=True)
    require(version.startswith('Lean (version 4.36.0,'), 'Expected Lean 4.36.0')
    source = HERE / 'Inv23.lean'
    audits = re.findall(r'^#print axioms (\w+)$', source.read_text(), re.MULTILINE)
    output = subprocess.check_output([lean, '-DwarningAsError=true', str(source)], cwd=REPO, text=True)
    allowed = {'propext', 'Classical.choice', 'Quot.sound'}
    for theorem in audits:
        match = re.search(
            rf"^'Inv23\.{theorem}' (?:depends on axioms: \[([^\]]*)\]|does not depend on any axioms)$",
            output, re.MULTILINE,
        )
        require(match is not None, f'Missing axiom audit for {theorem}')
        axioms = set((match[1] or '').split(', ')) - {''}
        require(axioms <= allowed, f'Unexpected axioms for {theorem}: {axioms - allowed}')
    print(f'PASS: Lean kernel and {len(audits)} theorem axiom audits')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--solc', default='solc')
    parser.add_argument('--lean', default='lean')
    args = parser.parse_args()
    check_binding(args.solc)
    check_proof(args.lean)
