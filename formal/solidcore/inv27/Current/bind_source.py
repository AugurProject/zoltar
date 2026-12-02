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


def compile_sources(solidity, solc, paths, oracle_pass=False):
    # Mirror the main compiler pass for the imported 0.8.28 compatibility sources.
    sources = {}
    for path in paths:
        content = (solidity / path).read_bytes().decode()
        if not oracle_pass and path.startswith(STATO + 'openOracle/'):
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;', 1)
        sources[path] = {'content': content}
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    expected = '0.8.28+commit.7893614a' if oracle_pass else '0.8.35+commit.47b9dedd'
    require(f'Version: {expected}.' in version, f'Unexpected solc: {version}')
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
    return output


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
    forwarded(pool['onSharedPriceAccepted'], 'acceptPrice', ['price', 'validUntil'])
    encoded = [node for node in descendants(ledger['acceptPrice']['body'])
               if node.get('nodeType') == 'FunctionCall'
               and node['expression'].get('memberName') == 'encodeCall']
    require(len(encoded) == 1
            and encoded[0]['arguments'][0].get('referencedDeclaration') == lifecycle['acceptPrice']['id']
            and [arg.get('name') for arg in encoded[0]['arguments'][1]['components']]
            == ['feed', 'price', 'validUntil'], 'Unexpected ledger lifecycle payload')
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
            constants = {node['id']: node['value'] for node in feed.values()
                         if node.get('constant') and node.get('value')}
            for node in descendants(validate['body']):
                if node.get('nodeType') == 'Return':
                    parts = node.get('expression', {}).get('components', [])
                    require(len(parts) == 3, 'Unexpected report validation return')
                    reason = constants.get(parts[0].get('referencedDeclaration'), parts[0])
                    require(reason.get('kind') == 'string' and reason.get('value')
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


def check_price_writes(feed, state, lifecycle, math, exposure, checkpoint):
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
    length = condition['leftExpression']
    require(references(branches[0]['condition'], accepted['declarations'][0])
            and condition.get('operator') == '==' and condition['rightExpression'].get('value') == '0'
            and length.get('memberName') == 'length'
            and length['expression'].get('kind') == 'typeConversion'
            and length['expression']['expression']['typeName'].get('name') == 'bytes'
            and references(length['expression']['arguments'][0], reason),
            'Canonical acceptance must require an empty validation reason')
    notification, = call_sites(complete, checkpoint['onSharedPriceAccepted'])
    require(any(node.get('id') == notification['id'] for node in descendants(branches[1]['trueBody']))
            and references(notification['arguments'][1], price), 'Unexpected canonical notification')

    accept = lifecycle['acceptPrice']
    feed_arg, delivered, expiry = accept['parameters']['parameters']
    uncertainty, = [node for node in descendants(accept['body'])
                    if node.get('nodeType') == 'VariableDeclarationStatement'
                    and [child.get('name') for child in node['declarations']] == ['uncertainty']]
    source = uncertainty['initialValue']
    check_call(source, exposure['targetPriceErrorForDispute'], [], 'uncertainty getter')
    require(references(source['expression']['expression'], feed_arg), 'Wrong uncertainty receiver')
    require(references(assigned_value(accept, state['acceptedPrice']), delivered)
            and references(assigned_value(accept, state['priceValidUntil']), expiry),
            'Unexpected ledger price or expiry assignment')
    for name in ('conservativePrice', 'liquidationPrice'):
        check_call(assigned_value(accept, state[name]), math[name],
                   [delivered, uncertainty['declarations'][0]], f'ledger {name} assignment')


def check_consumer_reads(ledger, lifecycle, state, index):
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
    check_call(required, index['requiredRep'],
               [commitment, state['conservativePrice'], ledger['securityMultiplierBps'], health],
               'required REP operands')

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


def main(solidity, solc, solc_oracle):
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
    checkpoint = members(output, STATO + 'SharedPoolPriceFeed.sol', 'ISharedPoolSecurityPoolPriceCheckpoint')
    exposure = members(output, STATO + 'interfaces/ICapitalAccounting.sol', 'ICapitalPriceExposure')
    index = members(output, STATO + 'SecurityPoolCommitmentIndex.sol', 'SecurityPoolCommitmentIndex')
    ledger_fields = ('acceptedPrice', 'conservativePrice', 'liquidationPrice', 'priceValidUntil')
    for contract, names in ((feed, ('lastPrice', 'lastSettlementTimestamp')), (state, ledger_fields)):
        for name in names:
            declaration = contract[name]
            require(declaration['stateVariable'] and declaration['visibility'] == 'public'
                    and declaration['mutability'] == 'mutable' and 'value' not in declaration,
                    f'Expected default-zero public storage for {name}')
    require(all(feed[name]['mutability'] == 'immutable'
                for name in ('minimumReportCollateral', 'targetPriceErrorForDispute', 'openOracle')),
            'Expected immutable feed inputs')
    check_writers(output, feed, {name: ['_completeReport'] for name in ('lastPrice', 'lastSettlementTimestamp')})
    check_writers(output, factory, {'sharedPriceFeeds': ['_getOrCreateSharedPriceFeed']})
    check_writers(output, pool, {'capitalLedger': ['_createCapital']})
    check_writers(output, state, {name: ['acceptPrice'] for name in ledger_fields})
    oracle = compile_sources(solidity, solc_oracle, [STATO + 'openOracle/OpenOracle.sol'], oracle_pass=True)
    require(set(oracle['sources']) <= set(manifest['current']), 'Unexpected OpenOracle import closure')
    check_calls(oracle, feed, math)
    check_transport(output, oracle, feed, pool, ledger, lifecycle)
    check_ledger_layout(output, state, ledger_fields)
    check_price_writes(feed, state, lifecycle, math, exposure, checkpoint)
    check_consumer_reads(ledger, lifecycle, state, index)
    check_raw_slices(solidity, output, manifest['rawSlices'])
    catalogue = (solidity.parent / 'docs/reference/invariants.html').read_text()
    claim = catalogue.split('id="inv-27">', 1)[1].split('<dl class="invariant-metadata">', 1)[0]
    require(sha256(' '.join(claim.split()).encode()).hexdigest() == manifest['catalogue'],
            'INV-27 catalogue changed')
    print(f"INV-27 checked the {len(output['sources'])}-file Solidity closure, price assignments and consumers, "
          "report ingress, cached reads and historical raw helper identity")


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3])
