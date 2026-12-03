"""Check the ordinary maturity call sites and replay the per-question reduction."""
import json
import os
import subprocess
from pathlib import Path

here = Path(__file__).resolve().parent
repo = Path(subprocess.check_output(['git', 'rev-parse', '--show-toplevel'], cwd=here, text=True).strip())
revision = '4eb5a58f4fc01b77427e8dfacea8edbc3fd38f3c'
directory = 'solidity/contracts/statoblast/'
names = ('SecurityPool', 'SecurityPoolServices', 'SecurityPoolCapitalLedger', 'SecurityPoolSettlement',
         'SecurityPoolSettlementBook', 'SecurityPoolSettlementPricing', 'SecurityPoolSettlementState',
         'SecurityPoolForkCoordinator', 'QuestionLedger', 'QuestionLedgerDelegate',
         'tokens/ShareToken', 'tokens/ERC1155')
paths = [directory + name + '.sol' for name in names]
for path in paths:
    if (repo / path).read_bytes() != subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=repo):
        raise SystemExit(f'Source differs from {revision}: {path}')
solc = os.environ.get('SOLC_035', 'solc-0.8.35')
if '0.8.35+commit.47b9dedd' not in subprocess.check_output([solc, '--version'], text=True):
    raise SystemExit('Expected solc 0.8.35')
request = {
    'language': 'Solidity', 'sources': {path: {'urls': [path]} for path in paths},
    'settings': {'remappings': ['@openzeppelin/contracts/=solidity/contracts/statoblast/openOracle/openzeppelin/contracts/'],
                 'outputSelection': {path: {'': ['ast']} for path in paths}},
}
for vendor in ('OpenOracle.sol', 'interfaces/ISignatureTransfer.sol', 'libraries/Errors.sol'):
    path = directory + 'openOracle/' + vendor
    source = subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=repo, text=True)
    request['sources'][path] = {'content': source.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)}
result = json.loads(subprocess.check_output([solc, '--base-path', '.', '--standard-json'], cwd=repo,
                                            input=json.dumps(request), text=True))
errors = [item['formattedMessage'] for item in result.get('errors', []) if item['severity'] == 'error']
if errors:
    raise SystemExit('\n'.join(errors))

def descendants(node):
    if isinstance(node, dict):
        yield node
        for child in node.values():
            yield from descendants(child)
    elif isinstance(node, list):
        for child in node:
            yield from descendants(child)

functions = {}
for path in paths:
    for contract in result['sources'][path]['ast']['nodes']:
        if contract['nodeType'] == 'ContractDefinition' and contract['contractKind'] == 'contract':
            for func in contract['nodes']:
                if func['nodeType'] == 'FunctionDefinition' and func.get('body'):
                    functions[func['id']] = (contract['name'] + '.' + func['name'], func['body'])

def callers(target):
    return {name for name, body in functions.values() for node in descendants(body)
            if node.get('nodeType') == 'FunctionCall' and
            functions.get(node['expression'].get('referencedDeclaration'), (None,))[0] == target}

book = 'SecurityPoolSettlementBook.'
engine = 'SecurityPoolSettlement.'
expected = {
    book + '_reserveClaim': {book + '_finalizeQuestion', book + '_freezeMatured'},
    book + '_finalizeQuestion': {book + 'finalizeQuestion', book + 'redeem'},
    book + '_freezeMatured': {book + 'sealForFork', book + 'freezeMatured'},
    book + 'freezeMatured': {engine + 'topUp'},
    book + 'finalizeQuestion': {engine + 'finalizeQuestion', engine + 'checkpointQuestion'},
    book + 'scheduleFinality': {engine + 'createChildUniverse', engine + 'scheduleFinality'},
    engine + 'scheduleFinality': {'SecurityPoolServices.onQuestionFinalityChanged'},
    engine + 'checkpointQuestion': {'SecurityPoolServices.checkpointQuestionSettlement'},
    engine + 'checkpointUniverse': {'SecurityPoolServices.checkpointCapitalFees'},
}
for target, wanted in expected.items():
    actual = callers(target)
    if actual != wanted:
        raise SystemExit(f'{target} callers: observed {sorted(actual)}, expected {sorted(wanted)}')
lean = os.environ.get('LEAN', 'lean')
if 'version 4.28.0,' not in subprocess.check_output([lean, '--version'], text=True):
    raise SystemExit('Expected Lean 4.28.0')
reports = subprocess.check_output([lean, '-DwarningAsError=true', str(here / 'Selection.lean')], text=True)
if reports != (here / 'axioms.txt').read_text():
    raise SystemExit(f'Unexpected theorem axiom reports:\n{reports}')
print(f'{len(expected)} maturity call-site sets and five theorem axiom reports verified.')
