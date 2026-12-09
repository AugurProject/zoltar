"""Check the current Solidity sources, call edges, ABI and layout for INV-40."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys


ZOLTAR = 'contracts/Zoltar.sol'
REP = 'contracts/ReputationToken.sol'
GENESIS = 'contracts/IExternalGenesisReputationToken.sol'
UTILS = 'contracts/statoblast/SecurityPoolUtils.sol'
PUBLIC_GETTERS = {
    'getForkThresholdAttoRep': '58cf5db4',
    'getUniverseTheoreticalSupplyAttoRep': '00368bb2',
}


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def descendants(node):
    if isinstance(node, dict):
        yield node
        for child in node.values():
            yield from descendants(child)
    elif isinstance(node, list):
        for child in node:
            yield from descendants(child)


def members(output, path):
    return next(node['nodes'] for node in output['sources'][path]['ast']['nodes']
                if node['nodeType'] == 'ContractDefinition')


def calls(function, declaration):
    return sum(node.get('nodeType') == 'FunctionCall' and
               node['expression'].get('referencedDeclaration') == declaration['id']
               for node in descendants(function['body']))


def position(field):
    return (field['slot'], field['offset'], field['type'])


def check_getter(contract, name, args, selector):
    entries = [item for item in contract['abi'] if item.get('name') == name]
    require(len(entries) == 1, f'Unexpected ABI entries for {name}')
    entry = entries[0]
    signature = f"{name}({','.join(args)})"
    require(entry['type'] == 'function' and entry['stateMutability'] == 'view'
            and [arg['type'] for arg in entry['inputs']] == args
            and [arg['type'] for arg in entry['outputs']] == ['uint256']
            and contract['evm']['methodIdentifiers'].get(signature) == selector,
            f'Unexpected ABI for {signature}')


def check_layout(zoltar, token):
    layout = zoltar['storageLayout']
    storage = {item['label']: item for item in layout['storage']}
    for field, slot in [('frozenGenesisTheoreticalSupply', '2'), ('burnedGenesisAttoRep', '6')]:
        require(position(storage[field]) == (slot, 0, 't_uint256'), f'Unexpected {field} layout')
    universe_map = storage['universes']
    map_type = layout['types'][universe_map['type']]
    require(universe_map['slot'] == '0' and universe_map['offset'] == 0
            and map_type['encoding'] == 'mapping' and map_type['key'] == 't_uint248',
            'Unexpected universes mapping layout')
    universe = {item['label']: item for item in layout['types'][map_type['value']]['members']}
    require(position(universe['forkTime']) == ('0', 0, 't_uint256'),
            'Unexpected universe forkTime layout')
    token_ref = universe['reputationToken']
    require(token_ref['slot'] == '3' and token_ref['offset'] == 0
            and layout['types'][token_ref['type']]['label'] == 'contract ReputationToken'
            and layout['types'][token_ref['type']]['numberOfBytes'] == '20',
            'Unexpected universe reputationToken layout')
    child_storage = {item['label']: item for item in token['storageLayout']['storage']}
    require(position(child_storage['totalTheoreticalSupplyAttoRep']) == ('5', 0, 't_uint256'),
            'Unexpected child theoretical supply layout')


def unwrap(node):
    while node.get('nodeType') == 'TupleExpression' and len(node['components']) == 1:
        node = node['components'][0]
    return node


def check_half(output):
    """`nonDecisionThresholdAttoRep(t)` is exactly `return t / 2 + (t % 2);`."""
    utils = {node['name']: node for node in members(output, UTILS) if 'name' in node}
    half = utils['nonDecisionThresholdAttoRep']
    params = half['parameters']['parameters']
    returns = half['returnParameters']['parameters']
    require(half['kind'] == 'function' and half['visibility'] == 'internal'
            and half['stateMutability'] == 'pure' and not half['modifiers']
            and [p['typeDescriptions']['typeString'] for p in params] == ['uint256']
            and [p['typeDescriptions']['typeString'] for p in returns] == ['uint256']
            and len(half['body']['statements']) == 1
            and half['body']['statements'][0]['nodeType'] == 'Return',
            'Unexpected non-decision threshold signature')
    param = params[0]['id']

    def operation(node, operator):
        node = unwrap(node)
        return (node.get('nodeType') == 'BinaryOperation' and node['operator'] == operator
                and unwrap(node['leftExpression']).get('referencedDeclaration') == param
                and unwrap(node['rightExpression']).get('nodeType') == 'Literal'
                and unwrap(node['rightExpression'])['value'] == '2')

    body = unwrap(half['body']['statements'][0]['expression'])
    require(body.get('nodeType') == 'BinaryOperation' and body['operator'] == '+'
            and operation(body['leftExpression'], '/') and operation(body['rightExpression'], '%'),
            'Unexpected non-decision threshold body')


def check_calls(output):
    zoltar = {node['name']: node for node in members(output, ZOLTAR) if 'name' in node}
    fork = zoltar['getForkThresholdAttoRep']
    supply = zoltar['getUniverseTheoreticalSupplyAttoRep']
    helper = zoltar['_forkThresholdAttoRep']
    require(helper['visibility'] == 'private' and calls(fork, helper) == 1
            and calls(fork, supply) == 1, 'Unexpected threshold getter call graph')
    check_half(output)
    for path in (GENESIS, REP):
        getter = next(node for node in members(output, path)
                      if node.get('name') == 'getTotalTheoreticalSupply')
        require(calls(supply, getter) == 1, f'Unexpected supply call edge for {path}')
    for name in ('forkThresholdDivisor', 'genesisReputationToken'):
        require(zoltar[name]['mutability'] == 'immutable', f'Expected immutable {name}')


def main(solidity, solc):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Unexpected solc: {version}')
    pins = json.loads(Path(__file__).with_name('sources.json').read_text())
    sources = {}
    for path, digest in pins.items():
        data = (solidity / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'INV-40 source changed: {path}')
        sources[path] = {'content': data.decode()}
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {
            '*': {'': ['ast']},
            ZOLTAR: {'Zoltar': ['abi', 'evm.methodIdentifiers', 'storageLayout']},
            REP: {'ReputationToken': ['abi', 'evm.methodIdentifiers', 'storageLayout']},
            GENESIS: {'IExternalGenesisReputationToken': ['abi', 'evm.methodIdentifiers']},
        }},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=30))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    zoltar = output['contracts'][ZOLTAR]['Zoltar']
    token = output['contracts'][REP]['ReputationToken']
    external = output['contracts'][GENESIS]['IExternalGenesisReputationToken']
    for name, selector in PUBLIC_GETTERS.items():
        check_getter(zoltar, name, ['uint248'], selector)
    for provider in (external, token):
        check_getter(provider, 'getTotalTheoreticalSupply', [], '238d3590')
    check_layout(zoltar, token)
    check_calls(output)
    print(f'INV-40 verified {len(sources)} current source pins, four selectors, storage layout, call edges and the non-decision body')


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
