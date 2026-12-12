"""Bind the INV-27 projection to the audited Solidity and raw helper slices."""

from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
STATO = 'contracts/statoblast/'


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


def compile_sources(solidity, solc, paths):
    # The main compiler profile (solidity/ts/compile.ts) compiles the imported OpenOracle
    # sources' exact 0.8.28 pragma as the main 0.8.39 pragma; the rewrite happens in memory.
    sources = {}
    for path in paths:
        content = (solidity / path).read_bytes().decode()
        if path.startswith(STATO + 'openOracle/'):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
        sources[path] = {'content': content}
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Unexpected solc: {version}')
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'remappings': ['@openzeppelin/=' + STATO + 'openOracle/openzeppelin/'],
            'outputSelection': {'*': {'': ['ast'], '*': ['abi', 'storageLayout']}},
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--base-path', '.', '--standard-json'], cwd=solidity,
        input=json.dumps(request), text=True, timeout=60))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    output['text'] = {unit['id']: sources[path]['content'].encode() for path, unit in output['sources'].items()}
    return output


def source_text(output, node):
    start, length, file_id = map(int, node['src'].split(':'))
    return output['text'][file_id][start:start + length].decode()


def statement_texts(output, body):
    return [source_text(output, statement) for statement in body['statements']]


def members(output, path, contract):
    node = next(node for node in output['sources'][path]['ast']['nodes']
                if node.get('nodeType') == 'ContractDefinition' and node['name'] == contract)
    return {item.get('name', ''): item for item in node['nodes']}


def writers(output, declaration):
    result = []
    for unit in output['sources'].values():
        for function in descendants(unit['ast']):
            if function.get('nodeType') != 'FunctionDefinition':
                continue
            for node in descendants(function.get('body')):
                target = None
                if node.get('nodeType') == 'Assignment':
                    target = node['leftHandSide']
                if node.get('nodeType') == 'UnaryOperation' and node['operator'] in ('++', '--', 'delete'):
                    target = node['subExpression']
                if any(part.get('referencedDeclaration') == declaration['id']
                       for part in descendants(target)):
                    result.append(function['name'] or function['kind'])
    return sorted(result)


def check_writers(output, contract, expected):
    for name, functions in expected.items():
        require(writers(output, contract[name]) == sorted(functions),
                f'Unexpected writers to {name}: {writers(output, contract[name])}')


def call_sites(function, declaration):
    return [node for node in descendants(function['body'])
            if node.get('nodeType') == 'FunctionCall'
            and node['expression'].get('referencedDeclaration') == declaration['id']]


def check_calls(oracle, feed, math):
    for name in ('conservativePrice', 'liquidationPrice'):
        check_call(returned_value(feed[name]), math[name],
                   [feed['lastPrice'], feed['targetPriceErrorForDispute']], f'feed {name} return')
    for route in ('settleReport', 'recoverReport'):
        calls = call_sites(feed[route], feed['_completeReport'])
        require(len(calls) == 1 and [arg['name'] for arg in calls[0]['arguments']]
                == ['reportId', 'amount1', 'amount2', 'candidate'], f'Unexpected {route} forwarding')
    require(len(call_sites(feed['_completeReport'], feed['_validateSettledReport'])) == 1,
            'Missing report validation')
    expected = [('currentAmount1', 'uint128'), ('currentAmount2', 'uint128')]
    oracle_abi = oracle['contracts'][STATO + 'openOracle/OpenOracle.sol']['OpenOracle']['abi']
    stored = next(item for item in oracle_abi if item.get('name') == 'storedGame')
    require([(field['name'], field['type']) for field in stored['outputs'][:2]] == expected,
            'Unexpected stored-game amount ABI')


def forwarded(function, callee, arguments, offset=0):
    calls = [node for node in descendants(function['body'])
             if node.get('nodeType') == 'FunctionCall'
             and (node['expression'].get('memberName') or node['expression'].get('name')) == callee]
    require(len(calls) == 1, f"Unexpected {function['name']} → {callee} call sites")
    require([arg.get('name') for arg in calls[0]['arguments'][offset:offset + len(arguments)]]
            == arguments, f"Unexpected {function['name']} → {callee} operands")


def check_transport(output, oracle, feed, pool, ledger, lifecycle):
    upstream = members(oracle, STATO + 'openOracle/OpenOracle.sol', 'OpenOracle')
    escrow = members(output, STATO + 'SharedPoolReportEscrow.sol', 'SharedPoolReportEscrow')
    for local in ('currentAmount1', 'currentAmount2'):
        declarations = [node for node in descendants(upstream['settle']['body'])
                        if node.get('nodeType') == 'VariableDeclaration' and node.get('name') == local]
        require(len(declarations) == 1 and declarations[0]['typeDescriptions']['typeString'] == 'uint128',
                f'Unexpected settlement local {local}')
    forwarded(upstream['settle'], 'encodeWithSelector', ['reportId', 'currentAmount1', 'currentAmount2'], 1)
    forwarded(escrow['openOracleCallback'], 'settleReport', ['id', 'amount1', 'amount2'])
    # The ledger accepts prices only from the pool's registered feed for its universe.
    modifier = ledger['onlyPriceFeed']
    require(any(' '.join(text.split()) ==
                "require(msg.sender == ISecurityPool(securityPool()).priceFeed(universeId()), 'Only canonical shared feed')"
                for text in statement_texts(output, modifier['body'])), 'Unexpected ledger feed authentication')
    require([item['modifierName']['name'] for item in ledger['acceptPrice']['modifiers']] == ['onlyPriceFeed'],
            'Ledger price acceptance must authenticate the feed')
    require(' '.join(source_text(output, returned_value(pool['priceFeed'])).split())
            == 'factory.sharedPriceFeeds(address(this), universeId)', 'Unexpected pool feed lookup')
    require(pool['factory']['mutability'] == 'immutable', 'Expected an immutable pool factory')
    encoded = [node for node in descendants(ledger['acceptPrice']['body'])
               if node.get('nodeType') == 'FunctionCall'
               and node['expression'].get('memberName') == 'encodeCall']
    require(len(encoded) == 1
            and encoded[0]['arguments'][0].get('referencedDeclaration') == lifecycle['acceptPrice']['id']
            and [arg.get('name') for arg in encoded[0]['arguments'][1]['components']]
            == ['price', 'validUntil', 'epoch', 'uncertainty'], 'Unexpected ledger lifecycle payload')
    utils = members(output, STATO + 'SecurityPoolUtils.sol', 'SecurityPoolUtils')
    precision = utils['PRICE_PRECISION']
    require(precision['value']['value'] == '1e18', 'Unexpected funded-price precision')
    for route in ('_validateSettledReport', 'reportAuthorization'):
        price_calls = [node for node in descendants(feed[route]['body'])
                       if node.get('nodeType') == 'FunctionCall'
                       and node['expression'].get('memberName') == 'mulDiv']
        require(len(price_calls) == 1
                and [arg.get('name') for arg in price_calls[0]['arguments']]
                == ['amount2', None, 'amount1']
                and price_calls[0]['arguments'][1].get('referencedDeclaration') == precision['id'],
                f'Unexpected funded-price operands in {route}')
        require(len(call_sites(feed[route], feed['_isProfitableForExposure'])) == 1,
                f'Missing profitability check in {route}')
        if route == 'reportAuthorization':
            local_price, = [node['declarations'][0] for node in feed[route]['body']['statements']
                            if node.get('nodeType') == 'VariableDeclarationStatement'
                            and node.get('initialValue', {}).get('id') == price_calls[0]['id']]
            result = feed[route]['returnParameters']['parameters'][0]
            helper = members(output, STATO + 'OraclePriceMath.sol', 'OraclePriceMath')['conservativePrice']
            check_call(assigned_value(feed[route], result), helper,
                       [local_price, feed['targetPriceErrorForDispute']], 'authorization floor operands')
            returned = returned_value(feed[route])
            require(returned.get('nodeType') == 'TupleExpression'
                    and [part.get('referencedDeclaration') for part in returned['components']]
                    == [result['id'], feed['acceptedEpoch']['id']], 'Unexpected report authorization return')
        else:
            validate = feed[route]
            price = validate['returnParameters']['parameters'][2]
            check_writers(output, {'price': price}, {'price': [route]})
            require(any(assigns_to(stmt.get('expression', {}), price)
                        and stmt['expression']['rightHandSide']['id'] == price_calls[0]['id']
                        for stmt in validate['body']['statements']),
                    'Expected unconditional assignment of the funded quotient to the return price')
            for node in descendants(validate['body']):
                if node.get('nodeType') == 'Return':
                    parts = node.get('expression', {}).get('components', [])
                    require(len(parts) == 3, 'Unexpected report validation return')
                    reason = parts[0]
                    require(reason.get('nodeType') == 'MemberAccess'
                            and reason['expression'].get('name') == 'PriceReportRejectionReason'
                            and reason['memberName'] != 'None'
                            and all(part.get('value') == '0' for part in parts[1:]),
                            'Expected an explicit rejection with zero timestamp and price')


def assigns_to(node, declaration):
    return node.get('nodeType') == 'Assignment' and node['operator'] == '=' and (
        node['leftHandSide'].get('referencedDeclaration') == declaration['id'])


def assigned_value(function, declaration):
    matches = [node for node in descendants(function['body']) if assigns_to(node, declaration)]
    require(len(matches) == 1, f"Missing distinct assignment to {declaration['name']}")
    return matches[0]['rightHandSide']


def returned_value(function):
    returns = [node['expression'] for node in descendants(function['body'])
               if node.get('nodeType') == 'Return']
    require(len(returns) == 1, f"Unexpected return sites in {function['name']}")
    return returns[0]


def references(node, declaration):
    return node.get('referencedDeclaration') == declaration['id']


def check_call(node, declaration, operands, label):
    require(node.get('nodeType') == 'FunctionCall' and references(node['expression'], declaration)
            and [arg.get('referencedDeclaration') for arg in node['arguments']]
            == [operand['id'] for operand in operands], f'Unexpected {label}')


def check_ledger_layout(output, state, names):
    layouts = []
    for contract in ('SecurityPoolCapitalLedger', 'SecurityPoolCapitalLifecycleDelegate'):
        storage = output['contracts'][STATO + contract + '.sol'][contract]['storageLayout']['storage']
        fields = {field['astId']: field for field in storage}
        layouts.append([tuple(fields[state[name]['id']][key] for key in ('slot', 'offset', 'type'))
                        for name in names])
    require(layouts[0] == layouts[1], 'Lifecycle delegate price storage differs from ledger')


def check_price_writes(output, feed, state, lifecycle, math, ledger):
    complete = feed['_completeReport']
    validation, = call_sites(complete, feed['_validateSettledReport'])
    result, = [node for node in descendants(complete['body'])
               if node.get('nodeType') == 'VariableDeclarationStatement'
               and node.get('initialValue', {}).get('id') == validation['id']]
    reason, timestamp, price = result['declarations']
    require([part['name'] for part in (reason, timestamp, price)]
            == ['reason', 'priceTimestamp', 'candidatePrice'], 'Unexpected validation results')
    check_call(validation, feed['_validateSettledReport'], complete['parameters']['parameters'][:3],
               'report validation operands')
    require(references(assigned_value(complete, feed['lastPrice']), price)
            and references(assigned_value(complete, feed['lastSettlementTimestamp']), timestamp),
            'Unexpected canonical cache assignment values')
    branches = [node for node in descendants(complete['body'])
                if node.get('nodeType') == 'IfStatement'
                and any(assigns_to(child, feed['lastPrice']) for child in descendants(node['trueBody']))]
    require([node['condition'].get('name') for node in branches] == ['accepted', 'canonicalUpdated'],
            'Unexpected canonical cache guards')
    newer, = [node for node in descendants(complete['body'])
              if node.get('nodeType') == 'VariableDeclarationStatement'
              and [child.get('name') for child in node['declarations']] == ['canonicalUpdated']]
    comparison = newer['initialValue']
    require(comparison.get('operator') == '>' and references(comparison['leftExpression'], timestamp)
            and references(comparison['rightExpression'], feed['lastSettlementTimestamp']),
            'Expected strictly newer canonical timestamp')
    require(references(branches[1]['condition'], newer['declarations'][0]),
            'Canonical guard must use the timestamp comparison')
    accepted, = [node for node in descendants(complete['body'])
                 if node.get('nodeType') == 'VariableDeclarationStatement'
                 and [child.get('name') for child in node['declarations']] == ['accepted']]
    condition = accepted['initialValue']
    require(references(branches[0]['condition'], accepted['declarations'][0])
            and condition.get('operator') == '==' and references(condition['leftExpression'], reason)
            and condition['rightExpression'].get('memberName') == 'None'
            and condition['rightExpression']['expression'].get('name') == 'PriceReportRejectionReason',
            'Canonical acceptance must require no validation rejection')
    # The feed forwards the accepted price straight to its universe's capital ledger, with the
    # feed's immutable uncertainty.
    notification, = call_sites(complete, ledger['acceptPrice'])
    require(any(node.get('id') == notification['id'] for node in descendants(branches[1]['trueBody']))
            and references(notification['arguments'][0], price)
            and references(notification['arguments'][3], feed['targetPriceErrorForDispute'])
            and ' '.join(source_text(output, notification['expression']['expression']).split())
            == 'securityPool().capitalLedger(universeId())', 'Unexpected canonical notification')

    accept = lifecycle['acceptPrice']
    delivered, expiry, _, uncertainty = accept['parameters']['parameters']
    require([item['modifierName']['name'] for item in accept['modifiers']] == ['onlyDelegateCall'],
            'Lifecycle acceptance must run only by delegatecall')
    require(references(assigned_value(accept, state['acceptedPrice']), delivered)
            and references(assigned_value(accept, state['priceValidUntil']), expiry),
            'Unexpected ledger price or expiry assignment')
    for name in ('conservativePrice', 'liquidationPrice'):
        check_call(assigned_value(accept, state[name]), math[name],
                   [delivered, uncertainty], f'ledger {name} assignment')


def check_consumer_reads(output, ledger, lifecycle, state, index):
    valid = returned_value(state['isPriceValid'])
    require(valid.get('operator') == '<' and references(valid['rightExpression'], state['priceValidUntil'])
            and valid['leftExpression'].get('memberName') == 'timestamp'
            and valid['leftExpression']['expression'].get('name') == 'block', 'Unexpected ledger validity test')

    totals = ledger['totals']
    healthy = assigned_value(totals, totals['returnParameters']['parameters'][2])
    require(healthy.get('nodeType') == 'Conditional'
            and healthy['falseExpression'].get('value') == '0', 'Unexpected healthy commitment fallback')
    check_call(healthy['condition'], state['isPriceValid'], [], 'healthy commitment validity check')
    check_call(healthy['trueExpression'], index['eligibleCommitment'], [state['conservativePrice']],
               'healthy commitment price')

    commitment, health = ledger['requiredRep']['parameters']['parameters']
    required = returned_value(ledger['requiredRep'])
    require(required.get('nodeType') == 'FunctionCall' and references(required['expression'], index['requiredRep'])
            and references(required['arguments'][0], commitment)
            and references(required['arguments'][1], state['conservativePrice'])
            and required['arguments'][2].get('nodeType') == 'FunctionCall'
            and references(required['arguments'][2]['expression'], ledger['securityMultiplierBps'])
            and references(required['arguments'][3], health), 'Unexpected required REP operands')
    # The multiplier is clone word 4 of the ledger's binding and cannot change.
    require(' '.join(source_text(output, returned_value(ledger['securityMultiplierBps'])).split())
            == 'SecurityPoolBoundClones.word(4, CAPITAL_BINDING_WORDS)', 'Unexpected security multiplier source')

    for call in (healthy['trueExpression'], required):
        require(references(call['expression']['expression'], state['commitmentIndex']),
                'Wrong commitment index receiver')
    for name in ('acceptPrice', 'finishForkImport'):
        entry = lifecycle[name]
        observed, = call_sites(entry, index['observeHealthy'])
        check_call(observed, index['observeHealthy'], [state['liquidationPrice']], f'{name} observation price')
        require(references(observed['expression']['expression'], state['commitmentIndex']),
                f'Wrong {name} observation receiver')
        guard, = [node['condition'] for node in entry['body']['statements']
                  if node.get('nodeType') == 'IfStatement'
                  and node['trueBody'].get('expression', {}).get('id') == observed['id']]
        if name == 'finishForkImport':
            check_call(guard, state['isPriceValid'], [], 'fork activation price validity')
        else:
            statements = entry['body']['statements']
            write, = [i for i, stmt in enumerate(statements)
                      if assigns_to(stmt.get('expression', {}), state['liquidationPrice'])]
            observation, = [i for i, stmt in enumerate(statements) if stmt.get('condition') is guard]
            require(write < observation, 'Liquidation observation precedes the new floor assignment')
            require(guard.get('operator') == '!' and references(guard['subExpression'], state['importing']),
                    'Expected liquidation observation outside fork import')


def check_raw_slices(solidity, output, raw_slices):
    for path, declarations in raw_slices.items():
        data = (solidity / path).read_bytes()
        ast = output['sources'][path]['ast']
        for name, digest in declarations.items():
            matches = [node for node in descendants(ast) if node.get('name') == name
                       and node.get('nodeType') in ('FunctionDefinition', 'VariableDeclaration')]
            require(len(matches) == 1, f'Ambiguous raw slice {path}:{name}')
            offset, length, _ = map(int, matches[0]['src'].split(':'))
            require(sha256(data[offset:offset + length]).hexdigest() == digest,
                    f'Raw helper slice differs from 7e1892163e: {path}:{name}')


def main(solidity, solc):
    manifest = json.loads((HERE / 'sources.json').read_text())
    for path, digest in manifest['current'].items():
        require(sha256((solidity / path).read_bytes()).hexdigest() == digest,
                f'INV-27 source changed: {path}')
    for path, digest in manifest['rawFiles'].items():
        require(sha256((solidity / path).read_bytes()).hexdigest() == digest,
                f'Raw dependency differs from 7e1892163e: {path}')
    output = compile_sources(solidity, solc, manifest['current'])
    require(set(output['sources']) == set(manifest['current']), 'Unexpected Solidity import closure')
    feed = members(output, STATO + 'SharedPoolPriceFeed.sol', 'SharedPoolPriceFeed')
    math = members(output, STATO + 'OraclePriceMath.sol', 'OraclePriceMath')
    pool = members(output, STATO + 'SecurityPool.sol', 'SecurityPool')
    factory = members(output, STATO + 'factories/SecurityPoolFactory.sol', 'SecurityPoolFactory')
    state = members(output, STATO + 'SecurityPoolCapitalState.sol', 'SecurityPoolCapitalState')
    ledger = members(output, STATO + 'SecurityPoolCapitalLedger.sol', 'SecurityPoolCapitalLedger')
    lifecycle = members(output, STATO + 'SecurityPoolCapitalLifecycleDelegate.sol',
                        'SecurityPoolCapitalLifecycleDelegate')
    index = members(output, STATO + 'SecurityPoolCommitmentIndex.sol', 'SecurityPoolCommitmentIndex')
    ledger_fields = ('acceptedPrice', 'conservativePrice', 'liquidationPrice', 'priceValidUntil')
    for contract, names in ((feed, ('lastPrice', 'lastSettlementTimestamp')), (state, ledger_fields)):
        for name in names:
            declaration = contract[name]
            require(declaration['stateVariable'] and declaration['visibility'] == 'public'
                    and declaration['mutability'] == 'mutable' and 'value' not in declaration,
                    f'Expected default-zero public storage for {name}')
    require(all(feed[name]['mutability'] == 'immutable'
                for name in ('targetPriceErrorForDispute', 'openOracle')),
            'Expected immutable feed inputs')
    # The collateral floor is the bound pool's positive constructor-set immutable.
    require(' '.join(source_text(output, returned_value(feed['minimumReportCollateral'])).split())
            == 'securityPool().minimumReportCollateral()', 'Unexpected feed collateral floor')
    require(' '.join(source_text(output, returned_value(feed['securityPool'])).split())
            == 'ISecurityPool(SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS))', 'Unexpected feed pool binding')
    require(pool['minimumReportCollateral']['mutability'] == 'immutable', 'Expected an immutable collateral floor')
    constructor = [node for node in pool.values() if node.get('kind') == 'constructor']
    require(len(constructor) == 1 and
            "require(origin.minimumReportCollateral > 0 && origin.minimumReportCollateral <= _factory.maximumReportCollateral(), 'Invalid report collateral floor')"
            in [' '.join(text.split()) for text in statement_texts(output, constructor[0]['body'])]
            and 'minimumReportCollateral = origin.minimumReportCollateral'
            in [' '.join(text.split()) for text in statement_texts(output, constructor[0]['body'])],
            'Expected a positive constructor collateral floor')
    check_writers(output, feed, {name: ['_completeReport'] for name in ('lastPrice', 'lastSettlementTimestamp')})
    check_writers(output, factory, {'sharedPriceFeeds': ['_getOrCreateSharedPriceFeed']})
    check_writers(output, pool, {'capitalLedger': ['_createCapital']})
    check_writers(output, state, {name: ['acceptPrice'] for name in ledger_fields})
    oracle = output
    check_calls(oracle, feed, math)
    check_transport(output, oracle, feed, pool, ledger, lifecycle)
    check_ledger_layout(output, state, ledger_fields)
    check_price_writes(output, feed, state, lifecycle, math, ledger)
    check_consumer_reads(output, ledger, lifecycle, state, index)
    check_raw_slices(solidity, output, manifest['rawSlices'])
    catalogue = (solidity.parent / 'docs/reference/invariants.html').read_text()
    claim = catalogue.split('id="inv-27">', 1)[1].split('<dl class="invariant-metadata">', 1)[0]
    require(sha256(' '.join(claim.split()).encode()).hexdigest() == manifest['catalogue'],
            'INV-27 catalogue changed')
    print(f"INV-27 checked the {len(output['sources'])}-file Solidity closure, price assignments and consumers, "
          "report ingress, cached reads and historical raw helper identity")


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve(), sys.argv[2])
