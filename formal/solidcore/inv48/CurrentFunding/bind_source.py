"""Check the pinned Solidity import closure and compiler-resolved funding calls."""

import hashlib
from decimal import Decimal
import json
from pathlib import Path
import subprocess
import sys

FEED = 'contracts/statoblast/SharedPoolPriceFeed.sol'
POOL_FACTORY = 'contracts/statoblast/factories/SecurityPoolFactory.sol'
UTILS = 'contracts/statoblast/SecurityPoolUtils.sol'
TYPES = 'contracts/statoblast/OraclePriceTypes.sol'
ORACLE_PREFIX = 'contracts/statoblast/openOracle/'
VENDOR_PREFIX = ORACLE_PREFIX + 'openzeppelin/contracts/'
IMPORT_PREFIX = '@openzeppelin/contracts/'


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


def declaration(node, kind, name):
    matches = [item for item in node['nodes']
               if item['nodeType'] == kind and item['name'] == name]
    require(len(matches) == 1, f'Expected one {kind} named {name}')
    return matches[0]


def main(solidity, solc, generated):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, f'Unexpected solc: {version}')
    manifest = json.loads(Path(__file__).with_name('sources.json').read_text())
    content = {}
    for path, digest in manifest.items():
        data = (solidity / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'Pinned source changed: {path}')
        content[path] = data

    # Match the production main compiler pass for OpenOracle imports.
    for path, data in list(content.items()):
        if path.startswith(ORACLE_PREFIX):
            content[path] = data.replace(b'pragma solidity 0.8.28;', b'pragma solidity 0.8.39;', 1)
        if path.startswith(VENDOR_PREFIX):
            content[IMPORT_PREFIX + path[len(VENDOR_PREFIX):]] = content[path]

    request = {
        'language': 'Solidity',
        'sources': {path: {'content': data.decode()} for path, data in content.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}, FEED: {'SharedPoolPriceFeed': ['abi']}}},
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=60))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    ast = {path: result['ast'] for path, result in output['sources'].items()}
    feed = declaration(ast[FEED], 'ContractDefinition', 'SharedPoolPriceFeed')

    def fn(name):
        return declaration(feed, 'FunctionDefinition', name)

    def source_text(node, path):
        start, length, _ = map(int, node['src'].split(':'))
        return content[path][start:start + length].decode()

    def check_call(caller, target, operands, path=FEED):
        matches = [item for item in descendants(caller['body'])
                   if item.get('nodeType') == 'FunctionCall'
                   and item['expression'].get('referencedDeclaration') == target['id']]
        require(len(matches) == 1, f"Expected one call from {caller['name']} to {target['name']}")
        actual = [source_text(arg, path) for arg in matches[0]['arguments']]
        require(actual == operands, f"Unexpected {target['name']} arguments: {actual}")

    public_routes = {
        'requestSecurityPoolPrice': 'getSettlementCallbackGasLimit()',
        'requestSecurityPoolPriceWithOperations': 'uint32(callbackGas)',
    }
    abi = output['contracts'][FEED]['SharedPoolPriceFeed']['abi']
    requests = {entry['name'] for entry in abi
                if entry['type'] == 'function' and entry['name'].startswith('requestSecurityPoolPrice')}
    require(requests == set(public_routes), f'Unexpected public routes: {requests}')
    for name in public_routes:
        check_call(fn(name), fn('_requestPrice'), [
            'proposedRepPerEthPrice', 'requestedInitialAttoWeth', 'bountyAttoEth',
            public_routes[name],
        ])
    for name in ('_requestPrice', '_quoteReportFunding', '_createReportEscrow'):
        require(fn(name)['visibility'] == 'private', f'{name} must be private')
    check_call(fn('_requestPrice'), fn('_quoteReportFunding'), [
        'proposedRepPerEthPrice', 'requestedInitialAttoWeth', 'bountyAttoEth',
    ])
    check_call(fn('_requestPrice'), fn('_createReportEscrow'), [
        'msg.sender', 'quote.collateralAmount', 'quote.repAttoRep', 'quote.haltAttoEth',
        'bountyAttoEth', 'callbackGasLimit',
    ])
    check_call(fn('_quoteReportFunding'), fn('minimumToken1ReportAttoEthForPrice'), [
        'proposedRepPerEthPrice',
    ])
    quote = fn('_quoteReportFunding')
    assignments = [source_text(item, FEED) for item in quote['body']['statements']
                   if item['nodeType'] == 'ExpressionStatement'
                   and item['expression']['nodeType'] == 'Assignment']
    require(assignments[:2] == [
        'quote.collateralAmount = requestedInitialAttoWeth',
        'quote.repAttoRep = Math.mulDiv(quote.collateralAmount, proposedRepPerEthPrice, '
        'SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil)',
    ], f'Unexpected quote assignments: {assignments}')
    transfers = [item for item in descendants(fn('_createReportEscrow')['body'])
                 if item.get('nodeType') == 'MemberAccess' and item['memberName'] == 'transferFrom']
    require(len(transfers) == 1 and source_text(transfers[0], FEED) == 'rep.transferFrom',
            'Expected the REP transfer in the private helper')
    erc20 = declaration(ast['contracts/ERC20.sol'], 'ContractDefinition', 'ERC20')
    transfer_from = declaration(erc20, 'FunctionDefinition', 'transferFrom')
    require(transfers[0]['referencedDeclaration'] == transfer_from['id'],
            'Unexpected REP transfer implementation')
    check_call(fn('_createReportEscrow'), transfer_from,
               ['sponsor', 'address(escrow)', 'repAmount'])

    pool_factory = declaration(ast[POOL_FACTORY], 'ContractDefinition', 'SecurityPoolFactory')
    factory_entry = declaration(pool_factory, 'FunctionDefinition', '_getOrCreateSharedPriceFeed')
    clones = declaration(ast['contracts/statoblast/SecurityPoolBoundClones.sol'],
                         'ContractDefinition', 'SecurityPoolBoundClones')
    check_call(factory_entry, declaration(clones, 'FunctionDefinition', 'create2'), [
        'address(sharedPriceFeedImplementation)', 'abi.encode(securityPool, universeId, rep)',
        'keccak256(abi.encode(securityPool, universeId))',
    ], POOL_FACTORY)
    factory_body = ' '.join(source_text(factory_entry['body'], POOL_FACTORY).split())
    require('address rep = address(zoltar.getRepToken(universeId));' in factory_body
            and "require(rep != address(0), 'REP token missing');" in factory_body,
            'Unexpected canonical REP selection')
    rep_body = ' '.join(source_text(fn('reputationToken')['body'], FEED).split())
    require(rep_body == '{ return ReputationToken(SecurityPoolBoundClones.boundAddress(2, BINDING_WORDS)); }',
            'Unexpected feed REP binding')
    require(declaration(feed, 'VariableDeclaration', 'BINDING_WORDS')['value']['value'] == '3',
            'Unexpected feed binding length')
    check_call(fn('_createReportEscrow'), fn('reputationToken'), [])

    utils = declaration(ast[UTILS], 'ContractDefinition', 'SecurityPoolUtils')
    scale = declaration(utils, 'VariableDeclaration', 'PRICE_PRECISION')['value']['value']
    percentage = declaration(ast[TYPES], 'VariableDeclaration',
                             'OPEN_ORACLE_PERCENTAGE_PRECISION')['value']['value']
    generated.write_text(
        'namespace Inv48.CurrentFunding\n'
        f'def scale : Nat := {int(Decimal(scale))}\n'
        f'def percentagePrecision : Nat := {int(Decimal(percentage))}\n'
        'end Inv48.CurrentFunding\n')
    print('INV-48 checked pinned sources, public routes, private helper and REP call')


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2], Path(sys.argv[3]))
