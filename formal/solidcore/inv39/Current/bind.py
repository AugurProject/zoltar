"""Check the reviewed Solidity closure and generate the Lean selector census."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
CONTRACTS = 'solidity/contracts/'
ZOLTAR = CONTRACTS + 'Zoltar.sol'
TOKEN = CONTRACTS + 'ReputationToken.sol'
ERC20 = CONTRACTS + 'ERC20.sol'
AUTH = CONTRACTS + 'vendor/authorization/ERC20Authorization.sol'

MOVEMENT = {
    'mint': ('address', 'uint256'),
    'burn': ('address', 'uint256'),
    'transfer': ('address', 'uint256'),
    'transferFrom': ('address', 'address', 'uint256'),
    'transferWithAuthorization': ('address', 'address', 'uint256', 'uint256', 'uint256', 'bytes32', 'uint8', 'bytes32', 'bytes32'),
    'receiveWithAuthorization': ('address', 'address', 'uint256', 'uint256', 'uint256', 'bytes32', 'uint8', 'bytes32', 'bytes32'),
    'initialize': ('uint248', 'uint256', 'uint256'),
}
OTHER_WRITES = {
    'approve': ('address', 'uint256'),
    'permit': ('address', 'address', 'uint256', 'uint256', 'uint8', 'bytes32', 'bytes32'),
    'cancelAuthorization': ('address', 'bytes32', 'uint8', 'bytes32', 'bytes32'),
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def walk(node):
    if isinstance(node, dict):
        if 'nodeType' in node:
            yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def named(nodes, name, kind):
    found = [n for n in nodes if n['nodeType'] == kind and n.get('name') == name]
    require(len(found) == 1, f'Expected one {kind} named {name}')
    return found[0]


def bind(solc, output):
    version = subprocess.check_output([solc, '--version'], text=True)
    require('Version: 0.8.39+' in version, 'Use solc 0.8.39')
    pins = dict(reversed(line.split(maxsplit=1)) for line in (HERE / 'sources.sha256').read_text().splitlines())
    sources = {}
    for path, digest in pins.items():
        data = (ROOT / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'Reviewed source drift: {path}')
        sources[path] = {'content': data.decode()}

    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast'], '*': ['abi', 'storageLayout', 'evm.methodIdentifiers']}}},
    }), text=True))
    for issue in result.get('errors', []):
        require(issue['severity'] != 'error', issue['formattedMessage'])
    require(set(result['sources']) == set(sources), 'Unreviewed Solidity import')
    asts = {path: value['ast']['nodes'] for path, value in result['sources'].items()}
    z = named(asts[ZOLTAR], 'Zoltar', 'ContractDefinition')
    token = named(asts[TOKEN], 'ReputationToken', 'ContractDefinition')
    erc20 = named(asts[ERC20], 'ERC20', 'ContractDefinition')
    auth = named(asts[AUTH], 'ERC20Authorization', 'ContractDefinition')
    init = named(token['nodes'], 'initialize', 'FunctionDefinition')
    deploy = named(z['nodes'], 'ensureChild', 'FunctionDefinition')
    owner = named(token['nodes'], 'zoltar', 'VariableDeclaration')
    require(owner['mutability'] == 'immutable', 'Token owner must be immutable')
    modifier = named(token['nodes'], 'isZoltar', 'ModifierDefinition')
    require(init['visibility'] == 'external' and
            [m['modifierName']['referencedDeclaration'] for m in init['modifiers']] == [modifier['id']],
            'Unexpected initializer access')
    calls = [node for ast in asts.values() for node in walk(ast)
             if node.get('referencedDeclaration') == init['id']]
    require(len(calls) == 1 and calls[0] in list(walk(deploy)),
            'Expected one resolved initialize site in ensureChild')
    creations = [node for node in walk(z) if node['nodeType'] == 'NewExpression'
                 and node['typeName'].get('pathNode', {}).get('referencedDeclaration') == token['id']]
    require(len(creations) == 1 and creations[0] in list(walk(deploy)),
            'Expected one resolved ReputationToken creation site')
    statements = deploy['body']['statements']
    creation, initializer = statements[5], statements[8]
    require(creation['nodeType'] == 'VariableDeclarationStatement' and creations[0] in list(walk(creation)),
            'Unexpected child creation statement')
    local, = creation['declarations']
    options = creation['initialValue']['expression']
    require(options['nodeType'] == 'FunctionCallOptions' and options['names'] == ['salt'],
            'Child creation must use CREATE2')
    require(calls[0] in list(walk(initializer)) and
            calls[0]['expression'].get('referencedDeclaration') == local['id'],
            'Initializer target must be the fresh creation result')

    compiled = result['contracts'][TOKEN]['ReputationToken']
    layout = {item['label']: (item['slot'], item['offset']) for item in compiled['storageLayout']['storage']}
    require(layout == {'_balances': ('0', 0), '_allowances': ('1', 0), '_totalSupply': ('2', 0),
                       '_name': ('3', 0), '_symbol': ('4', 0), 'totalTheoreticalSupplyAttoRep': ('5', 0),
                       'universeId': ('6', 0), 'repNumber': ('7', 0)}, 'Storage projection drift')

    require(not any(item['type'] in ('fallback', 'receive') for item in compiled['abi']),
            'Unexpected token fallback entry')
    token_ids = compiled['evm']['methodIdentifiers']
    erc20_ids = result['contracts'][CONTRACTS + 'IERC20.sol']['IERC20']['evm']['methodIdentifiers']
    require(token_ids['initialize(uint248,uint256,uint256)'] not in erc20_ids.values(),
            'An ERC20 call could dispatch to initialize')

    functions = [item for item in compiled['abi'] if item['type'] == 'function']
    by_name = {item['name']: item for item in functions}
    require(len(by_name) == len(functions), 'Unexpected overloaded token selector')
    write_names = {item['name'] for item in functions if item['stateMutability'] not in ('view', 'pure')}
    require(write_names == MOVEMENT.keys() | OTHER_WRITES.keys(), 'Token mutator coverage drift')
    for name, signature in (MOVEMENT | OTHER_WRITES).items():
        require(tuple(p['type'] for p in by_name[name]['inputs']) == signature, f'Signature drift: {name}')
    require([erc20['id'], auth['id']] == [
        item for item in reversed(token['linearizedBaseContracts']) if item in (erc20['id'], auth['id'])
    ], 'Unexpected token inheritance order')
    definitions = {}
    for contract, names in [
        (token, ('mint', 'burn')),
        (erc20, ('transfer', 'transferFrom', '_transfer', '_mint', '_burn', '_update', '_spendAllowance')),
        (auth, ('transferWithAuthorization', 'receiveWithAuthorization', '_transferWithAuthorization')),
    ]:
        for name in names:
            resolved = [n for c in (token, erc20, auth) for n in c['nodes']
                        if n['nodeType'] == 'FunctionDefinition' and n.get('name') == name]
            require(len(resolved) == 1 and resolved[0] in contract['nodes'],
                    f'Unexpected dispatch for {name}')
            definitions[name] = resolved[0]
    tracked = {d['id'] for d in definitions.values()}
    for entry, helpers in {
        'mint': ['_mint'],
        'burn': ['_burn'],
        '_mint': ['_update'],
        '_burn': ['_update'],
        'transfer': ['_transfer'],
        'transferFrom': ['_spendAllowance', '_transfer'],
        'transferWithAuthorization': ['_transferWithAuthorization'],
        'receiveWithAuthorization': ['_transferWithAuthorization'],
        '_transferWithAuthorization': ['_transfer'],
        '_transfer': ['_update'],
    }.items():
        edges = [n['expression'].get('referencedDeclaration')
                 for n in walk(definitions[entry]['body']) if n['nodeType'] == 'FunctionCall']
        require([edge for edge in edges if edge in tracked] == [definitions[h]['id'] for h in helpers],
                f'Token movement call-path drift: {entry}')

    selectors = sorted(by_name)
    framing = sorted(by_name.keys() - MOVEMENT.keys())
    output.write_text(
        'namespace Inv39.Current\n'
        'inductive Selector where\n' +
        ''.join(f'  | {name}\n' for name in selectors) +
        'deriving DecidableEq\n\n'
        'def framingSelectors : List Selector := [' + ', '.join(f'.{name}' for name in framing) + ']\n'
        'end Inv39.Current\n'
    )
    print(f'Bound {len(sources)} current Solidity inputs and {len(selectors)} token selectors')


if __name__ == '__main__':
    bind(sys.argv[1], Path(sys.argv[2]))
