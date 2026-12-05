"""Enumerate the external-error boundary below every allowed operation."""
from collections import defaultdict
import re

INTERFACES = {
    'ICapitalFeeStreams': 'SecurityPoolCapitalFeeStreams',
    'ICapitalHost': 'SecurityPoolCapitalLedger',
    'ICapitalLedgerAccounting': 'SecurityPool',
    'ICapitalPriceExposure': 'SharedPoolPriceFeed',
    'ICapitalRepairAuctions': 'SecurityPoolForkCoordinator',
    'ICapitalServiceAccounting': 'SecurityPoolServices',
    'ICapitalServiceCash': 'SecurityPoolServices',
    'ICollateralConfig': 'SecurityPool',
    'ISecurityPoolRepairAuctionCapital': 'SecurityPoolRepairAuction',
    'ISecurityPoolServiceRoot': 'SecurityPool',
    'ISharedPoolSecurityPoolPriceCheckpoint': 'SecurityPool',
    'ISecurityPoolForkCoordinator': 'SecurityPoolForkCoordinator',
    'IStoredOpenOracleGame': 'OpenOracle',
    'ISecurityPoolFactory': 'SecurityPoolFactory',
}
KINDS = {'FunctionDefinition', 'ModifierDefinition', 'VariableDeclaration'}


def walk(node):
    if isinstance(node, dict):
        yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def audit(sources, compiled):
    nodes, owners, contracts = {}, {}, {}
    named = defaultdict(list)
    by_contract = defaultdict(list)
    event_ids = set()
    for path, obj in compiled.items():
        if '/test/' in path:
            continue
        for top in obj['ast']['nodes']:
            is_contract = top['nodeType'] == 'ContractDefinition'
            owner = top['id'] if is_contract else None
            if is_contract:
                contracts[owner] = top
                by_contract[top['name']].append(owner)
            for decl in top['nodes'] if is_contract else [top]:
                if decl['nodeType'] == 'EventDefinition':
                    event_ids.add(decl['id'])
                if decl['nodeType'] in KINDS:
                    i = decl['id']
                    nodes[i] = decl
                    owners[i] = top['name'] if is_contract else path
                    named[owner, decl['name']].append(i)

    def impl(contract, name):
        obj, = by_contract[contract]
        for base in contracts[obj]['linearizedBaseContracts']:
            if named[base, name]:
                return named[base, name]
        raise ValueError(f'No implementation of {contract}.{name}')

    feed = sources['contracts/statoblast/SharedPoolPriceFeed.sol']
    allow = feed.split('function _isReportOperation(', 1)[1].split('function ', 1)[0]
    selectors = re.findall(r'SecurityPoolCapitalLedger\.(\w+)\.selector', allow)
    assert len(set(selectors)) == len(selectors) == 12
    assert allow.count('selector ==') == 12 and '||' in allow
    work = [i for name in selectors + ['executeReportOperation']
            for i in impl('SecurityPoolCapitalLedger', name)]
    visited, token, low, assembly, vendor, resolved = set(), set(), set(), set(), set(), set()
    for_edges = set()
    while work:
        i = work.pop()
        if i in visited:
            continue
        visited.add(i)
        decl = nodes[i]
        origin = (owners[i], decl['name'])
        assert not decl.get('virtual'), origin
        for n in walk([decl.get('body'), decl.get('modifiers')]):
            kind = n.get('nodeType')
            if kind == 'FunctionCall' and n.get('kind') == 'functionCall':
                expr = n['expression']
                t = expr.get('typeDescriptions', {}).get('typeString', '')
                # Indirect function variables need their own target resolution.
                if re.match(r'function \(', t) and expr.get('referencedDeclaration') in nodes:
                    dst = nodes[expr['referencedDeclaration']]
                    assert dst['nodeType'] != 'VariableDeclaration' or dst['stateVariable'], origin
                if re.match(r'function \(', t) and expr.get('referencedDeclaration') not in nodes:
                    if expr['nodeType'] == 'Identifier':
                        assert expr.get('referencedDeclaration') in event_ids or (
                            expr.get('referencedDeclaration', 0) < 0 and
                            expr['name'] in ('mulmod', 'require', 'revert', 'type')), (origin, expr)
                    elif expr['nodeType'] == 'MemberAccess':
                        assert expr['memberName'] in ('decode', 'encodeCall', 'call', 'delegatecall'), (origin, expr)
                    elif expr['nodeType'] == 'NewExpression':
                        assert expr['typeName']['nodeType'] == 'ArrayTypeName', (origin, expr)
                if expr.get('nodeType') not in ('MemberAccess', 'Identifier', 'ElementaryTypeNameExpression',
                                                'NewExpression'):
                    assert not re.match(r'function \(', t), (origin, expr)
            if kind == 'YulFunctionCall':
                op = n['functionName']['name']
                if op in ('revert', 'return', 'call', 'callcode', 'delegatecall', 'staticcall',
                          'create', 'create2', 'selfdestruct'):
                    assembly.add((*origin, op))
            ref = n.get('referencedDeclaration')
            if ref not in nodes:
                if n.get('memberName') in ('call', 'delegatecall', 'staticcall', 'send', 'transfer'):
                    low.add((*origin, n['memberName']))
                continue
            dst = nodes[ref]
            target = (owners[ref], dst['name'])
            if dst['nodeType'] == 'VariableDeclaration':
                if dst['stateVariable'] and n.get('memberName') and ' external' in n['typeDescriptions']['typeString']:
                    for_edges.add((*origin, *target))
                continue
            if target[0] == 'IERC20':
                token.add((*origin, target[1]))
                continue
            if dst.get('body'):
                targets = [ref]
            else:
                resolved.add(target[0])
                targets = impl(INTERFACES[target[0]], target[1])
            for new in targets:
                pair = (owners[new], nodes[new]['name'])
                if pair[0] in ('OpenOracle', 'Panic', 'SafeCast') or pair[0] == 'Math':
                    vendor.add(pair)
                for_edges.add((*origin, *pair))
                work.append(new)

    assert ('SecurityPoolCapitalLedger', 'executeReportOperation', 'SecurityPool', 'priceFeed') in for_edges
    assert ('SharedPoolPriceFeed', 'reportAuthorization', 'OpenOracle', 'storedGame') in for_edges
    assert resolved == set(INTERFACES), resolved
    assert token == {('Collateral', 'send', 'balanceOf'), ('SafeERC20Ops', 'safeTransfer', 'transfer'),
                     ('SafeERC20Ops', 'safeTransferFrom', 'transferFrom')}, token
    assert low == {('DelegateCall', 'invoke', 'delegatecall'), ('SafeERC20Ops', '_callOptionalReturn', 'call'),
                   ('SecurityPoolCapitalLedger', 'executeReportOperation', 'call')}, low
    assert assembly == {('DelegateCall', 'bubbleRevert', 'revert'), ('Panic', 'panic', 'revert')}, assembly
    assert {name for owner, name in vendor if owner == 'OpenOracle'} == {'storedGame'}
    stored, = impl('OpenOracle', 'storedGame')
    assert nodes[stored]['stateVariable'] and nodes[stored]['typeName']['nodeType'] == 'Mapping'
    assert all(nodes[i].get('kind') != 'fallback' for i in visited)
    print(f'{len(selectors)} registered selectors, {len(visited)} reachable declarations, '
          f'{len(for_edges)} source edges, {len(resolved)} canonical interface resolutions')
    print('Token edges', sorted(token))
    return sorted(for_edges)
