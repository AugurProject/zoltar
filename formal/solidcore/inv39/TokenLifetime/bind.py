"""Audit the source projection used by the single-token lifetime proof."""

from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / 'Current'))
from bind import AUTH, CONTRACTS, ERC20, ROOT, TOKEN, ZOLTAR, bind, named, require, walk


def ref(node):
    return node.get('referencedDeclaration')


def root_lvalue(node):
    while node['nodeType'] == 'IndexAccess':
        node = node['baseExpression']
    return ref(node)


def audit(solc, output):
    # This also verifies the pinned bodies, exhaustive ABI, resolved movement edges,
    # storage layout and uniqueness of the creation and initializer sites.
    bind(solc, output.with_name('Inv39CurrentSource.lean'))
    sources = {}
    for line in (HERE.parent / 'Current' / 'sources.sha256').read_text().splitlines():
        digest, path = line.split(maxsplit=1)
        source = (ROOT / path).read_bytes()
        require(hashlib.sha256(source).hexdigest() == digest, f'Reviewed source drift: {path}')
        sources[path] = {'content': source.decode()}
    result = json.loads(subprocess.check_output([solc, '--standard-json'], input=json.dumps({
        'language': 'Solidity',
        'sources': sources,
        'settings': {'outputSelection': {'*': {'': ['ast'], '*': ['abi', 'evm.methodIdentifiers']}}},
    }), text=True))
    for issue in result.get('errors', []):
        require(issue['severity'] != 'error', issue['formattedMessage'])
    require(set(result.get('sources', {})) == set(sources), 'Incomplete AST closure')
    initializer_signature = 'initialize(uint248,uint256,uint256)'
    rep_methods = result['contracts'][TOKEN]['ReputationToken']['evm']['methodIdentifiers']
    initializer_selector = rep_methods[initializer_signature]
    for compiled_source in result['contracts'].values():
        for contract in compiled_source.values():
            for signature, selector in contract['evm']['methodIdentifiers'].items():
                require(selector != initializer_selector or signature == initializer_signature,
                        f'External selector aliases initialize: {signature}')
    asts = {path: value['ast']['nodes'] for path, value in result['sources'].items()}
    contracts = [(path, node) for path, nodes in asts.items() for node in nodes
                 if node['nodeType'] in ('ContractDefinition', 'FunctionDefinition')]
    declarations = [(path, member) for path, node in contracts
                    for member in node.get('nodes', [node])]
    token = named(asts[TOKEN], 'ReputationToken', 'ContractDefinition')
    erc20 = named(asts[ERC20], 'ERC20', 'ContractDefinition')
    zoltar = named(asts[ZOLTAR], 'Zoltar', 'ContractDefinition')
    fields = {}
    for contract, names in [(token, ('totalTheoreticalSupplyAttoRep', 'zoltar')),
                            (erc20, ('_totalSupply', '_balances'))]:
        for name in names:
            field = named(contract['nodes'], name, 'VariableDeclaration')
            require(field.get('value') is None, f'Unexpected declaration initializer: {name}')
            fields[field['id']] = name

    writes = Counter()
    low_level = Counter()
    assembly = Counter()
    for path, member in declarations:
        name = member.get('name') or member.get('kind')
        for node in walk(member):
            kind = node['nodeType']
            if kind == 'Assignment':
                field = fields.get(root_lvalue(node['leftHandSide']))
                if field:
                    writes[path, name, field, node['operator']] += 1
            if kind == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                require(root_lvalue(node['subExpression']) not in fields, 'Unexpected unary write')
            if kind == 'MemberAccess' and node['memberName'] in ('call', 'callcode', 'delegatecall', 'staticcall'):
                low_level[path, name, node['memberName']] += 1
            if kind == 'InlineAssembly':
                calls = tuple(n['functionName']['name'] for n in walk(node) if n['nodeType'] == 'YulFunctionCall')
                assembly[path, name, calls] += 1
            require(not (kind == 'Identifier' and node['name'] in ('selfdestruct', 'suicide')),
                    'Unexpected destruction instruction')

    require(writes == Counter({
        (TOKEN, 'constructor', 'zoltar', '='): 1,
        (TOKEN, 'initialize', 'totalTheoreticalSupplyAttoRep', '='): 1,
        (TOKEN, 'burn', 'totalTheoreticalSupplyAttoRep', '-='): 1,
        (ERC20, '_update', '_totalSupply', '+='): 1,
        (ERC20, '_update', '_totalSupply', '-='): 1,
        (ERC20, '_update', '_balances', '='): 1,
        (ERC20, '_update', '_balances', '+='): 1,
    }), f'Unexpected token writer census: {writes}')
    require(low_level == Counter({(CONTRACTS + 'SafeERC20Ops.sol', '_callOptionalReturn', 'call'): 1}),
            f'Unexpected low-level dispatch: {low_level}')
    require(assembly == Counter({
        (AUTH, '_authorizationStorage', ()): 1,
        (CONTRACTS + 'ZoltarQuestionData.sol', '_validatedOutcomeLabelHash', ('mstore',)): 1,
    }), f'Unexpected assembly census: {assembly}')

    safe = named(asts[CONTRACTS + 'SafeERC20Ops.sol'], 'SafeERC20Ops', 'ContractDefinition')
    erc_interface = named(asts[CONTRACTS + 'IERC20.sol'], 'IERC20', 'ContractDefinition')
    forwarding = named(safe['nodes'], '_callOptionalReturn', 'FunctionDefinition')
    edges = Counter()
    for path, member in declarations:
        for node in walk(member):
            if node['nodeType'] == 'FunctionCall' and ref(node['expression']) == forwarding['id']:
                token_arg, payload = node['arguments']
                require(ref(token_arg) == member['parameters']['parameters'][0]['id'] and
                        payload['nodeType'] == 'FunctionCall' and
                        payload['expression'].get('memberName') == 'encodeCall',
                        'Unexpected forwarded calldata')
                edges[path, member['name'], ref(payload['arguments'][0])] += 1
    require(edges == Counter({
        (CONTRACTS + 'SafeERC20Ops.sol', 'safe' + name[0].upper() + name[1:],
         named(erc_interface['nodes'], name, 'FunctionDefinition')['id']): 1
        for name in ('approve', 'transfer', 'transferFrom')
    }), f'Unexpected forwarding selectors: {edges}')

    deploy = named(zoltar['nodes'], 'deployChild', 'FunctionDefinition')
    install = named(token['nodes'], 'initialize', 'FunctionDefinition')
    create, snapshot, _, invocation = deploy['body']['statements'][5:9]
    require(create['initialValue']['arguments'][0]['arguments'][0]['name'] == 'this',
            'Unexpected child owner argument')
    snap_read = snapshot['initialValue']
    snap_field = named(zoltar['nodes'], 'childUniverseTheoreticalSupplySnapshotsAttoRep', 'VariableDeclaration')
    require(ref(snap_read['baseExpression']) == snap_field['id'] and
            ref(snap_read['indexExpression']) == deploy['parameters']['parameters'][0]['id'],
            'Initializer source must be the immediate parent snapshot read')
    call = invocation['expression']
    require(ref(call['expression']) == install['id'] and
            ref(call['arguments'][1]) == snapshot['declarations'][0]['id'],
            'Initializer cap argument drift')
    cap = named(token['nodes'], 'totalTheoreticalSupplyAttoRep', 'VariableDeclaration')
    stores = [node for node in walk(install['body']) if node['nodeType'] == 'Assignment'
              and ref(node['leftHandSide']) == cap['id']]
    require(len(stores) == 1 and ref(stores[0]['rightHandSide']) == install['parameters']['parameters'][1]['id'],
            'Initializer must write the cap argument verbatim')
    abi = result['contracts'][TOKEN]['ReputationToken']['abi']
    def width(typ):
        if typ == 'address':
            return 160
        if typ == 'bytes32':
            return 256
        require(typ.startswith('uint') and typ[4:].isdigit(), f'Unexpected ABI word: {typ}')
        return int(typ[4:])

    require(len(set(rep_methods.values())) == len(rep_methods), 'Ambiguous REP selector')
    lines = ['import Inv39CurrentSource', '', 'namespace Inv39.TokenLifetime',
             'def signature : Current.Selector → Nat × List Nat']
    for entry in sorted((e for e in abi if e['type'] == 'function'), key=lambda e: e['name']):
        name = entry['name']
        types = [arg['type'] for arg in entry['inputs']]
        selector = rep_methods[name + '(' + ','.join(types) + ')']
        widths = ', '.join(str(width(typ)) for typ in types)
        lines.append(f'  | .{name} => (0x{selector}, [{widths}])')
    selectors = ', '.join('.' + name.split('(')[0] for name in sorted(rep_methods))
    output.write_text('\n'.join(lines + [f'def selectors : List Current.Selector := [{selectors}]',
                                         'end Inv39.TokenLifetime', '']))
    print('Audited initializer snapshot, immutable owner, forwarding, and all supply and balance writers')


if __name__ == '__main__':
    audit(sys.argv[1], Path(sys.argv[2]))
