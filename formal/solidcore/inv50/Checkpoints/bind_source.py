"""Check the production source boundary and emit the Lean constant definitions."""

import json
from decimal import Decimal
from pathlib import Path
import subprocess
import sys
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3

BASELINE = '4874d5987c'
ROOT = 'solidity/contracts/statoblast/'
repo, solc = sys.argv[1:]


def run(*args, **kwargs):
    return subprocess.check_output(args, cwd=repo, **kwargs)


def require(ok, message):
    if not ok:
        sys.exit(message)


def pinned(path):
    source = (Path(repo) / path).read_bytes()
    require(PR3.matches(path, run('git', 'show', f'{BASELINE}:{path}'), source), f'Source drift: {path}')
    return source


version = run(solc, '--version').decode()
require('Version: 0.8.35+commit.47b9dedd.' in version, 'Expected solc 0.8.35')
# Compile the production protocol and its import closure, with no build products.
paths = run('git', 'ls-tree', '-r', '--name-only', BASELINE, ROOT).decode().splitlines()
inputs = {
    path: {'content': pinned(path).decode()}
    for path in paths
    if path.endswith('.sol')
}
# Widen the pinned legacy pragmas in memory for AST-only resolution.
for file in inputs.values():
    file['content'] = file['content'].replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
request = {
    'language': 'Solidity',
    'sources': inputs,
    'settings': {
        'outputSelection': {'*': {'': ['ast']}},
        'remappings': [f'@openzeppelin/={ROOT}openOracle/openzeppelin/'],
    },
}
result = json.loads(run(solc, '--standard-json', '--base-path', '.', input=json.dumps(request).encode()))
for issue in result.get('errors', []):
    require(issue['severity'] != 'error', issue['formattedMessage'])
for path in result['sources'].keys() - inputs.keys():
    pinned(path)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


contracts = [
    node for compiled in result['sources'].values()
    for node in compiled['ast']['nodes']
    if node['nodeType'] == 'ContractDefinition'
]


def declaration(contract, name, kind='FunctionDefinition'):
    owners = [node for node in contracts if node['name'] == contract]
    require(len(owners) == 1, f'Expected one AST contract: {contract}')
    hits = [
        node for node in owners[0]['nodes']
        if node['nodeType'] == kind and node['name'] == name
    ]
    require(len(hits) == 1, f'Expected one {contract}.{name}')
    return hits[0]


def direct_call(caller, callee):
    target = declaration(*callee)['id']
    require(any(
        node['nodeType'] == 'FunctionCall' and
        node['expression'].get('referencedDeclaration') == target
        for node in walk(declaration(*caller)['body'])
    ), f'Missing resolved call {caller} -> {callee}')


book = 'SecurityPoolSettlementBook'
pricing = 'SecurityPoolSettlementPricing'
math = 'SecurityPoolSettlementMath'
services = 'SecurityPoolServices'
capital = 'SecurityPoolCapitalLedger'
settlement = 'SecurityPoolSettlement'
purchase = 'SecurityPoolPurchase'

for caller, callee in [
    ((services, 'purchase'), (purchase, 'purchaseQuote')),
    ((services, 'purchase'), (capital, 'checkpoint')),
    ((settlement, 'checkpointUniverse'), (book, 'checkpointFees')),
    ((settlement, 'setFeesEnabled'), (book, 'setFeeAccrualEnabled')),
    ((settlement, '_collectFees'), (book, 'collectFees')),
    ((book, 'scaledQuestion'), (book, '_materializeFees')),
    ((book, '_materializeFees'), (book, '_feeTimestamp')),
    ((book, 'setFeeAccrualEnabled'), (book, '_syncFeeMode')),
    ((capital, '_setCommitment'), (capital, '_checkpointAccounting')),
    ((services, 'checkpointCapitalFees'), (settlement, 'checkpointUniverse')),
    ((services, 'checkpointCapitalFees'), (settlement, 'setFeesEnabled')),
    ((book, 'checkpointFees'), (book, '_accrueFees')),
    ((book, 'setFeeAccrualEnabled'), (book, '_accrueFees')),
    ((book, '_accrueFees'), (pricing, '_chargeFees')),
    ((book, '_accrueFees'), (book, '_feeIntegral')),
    ((book, '_materializeFees'), (book, '_fundedSeconds')),
    ((pricing, '_chargeFees'), (math, 'feeCash')),
    ((pricing, '_chargeFees'), (pricing, '_escrowFees')),
    ((math, 'feeCash'), (math, 'scaledValue')),
    ((pricing, 'quoteMintPrincipal'), (pricing, '_quoteMint')),
    ((pricing, 'quoteMintPrincipal'), (math, 'principal')),
    ((pricing, 'quoteMintPrincipal'), (math, 'rawValue')),
    ((pricing, '_quoteMint'), (pricing, '_mintUnits')),
    ((pricing, '_mintUnits'), (math, 'mintUnits')),
    ((purchase, 'purchaseQuote'), (pricing, 'quoteMintPrincipal')),
]:
    direct_call(caller, callee)

# Distinguish the two persisted arithmetic updates from the view conversion.
principal_writers = {
    (owner['name'], function['name'], node['operator'])
    for owner in contracts
    for function in owner['nodes']
    if function['nodeType'] == 'FunctionDefinition'
    for node in walk(function.get('body'))
    if node['nodeType'] == 'Assignment'
    and node['leftHandSide'].get('memberName') == 'feePrincipalAttoEth'
}
require(principal_writers == {
    (book, 'mint', '+='),
    (book, 'redeem', '='),
    (pricing, 'question', '='),
}, f'Unexpected question principal assignments: {principal_writers}')
require(declaration(pricing, 'question')['stateMutability'] == 'view',
        'Expected raw principal valuation to be view-only')

scale = declaration(math, 'SCALE', 'VariableDeclaration')['value']
require(scale['nodeType'] == 'Literal', 'Expected a literal settlement scale')
print(f"namespace OneResolutionFee\ndef scale : Nat := {int(Decimal(scale['value']))}\nend OneResolutionFee")
