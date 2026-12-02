"""Bind INV-02 to current Solidity and check deployed arithmetic fixtures."""

from collections import Counter
from decimal import Decimal
import hashlib
import json
from math import gcd
from pathlib import Path
import subprocess
import sys
import time
from urllib.request import Request, urlopen


STATO = 'contracts/statoblast/'
INDEX = STATO + 'SecurityPoolCommitmentIndex.sol'
HARNESS = 'contracts/test/statoblast/CommitmentIndexHarness.sol'
VENDOR = STATO + 'openOracle/'
BPS = 10_000
SCALE = 10**18
MAX_ATTO_REP = 11_000_000 * SCALE
WORD_MAX = 2**256 - 1


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def compile_sources(root, solc):
    version = subprocess.check_output([solc, '--version'], text=True, timeout=30)
    require('Version: 0.8.35+commit.47b9dedd.' in version, f'Unexpected solc: {version}')
    pins = json.loads(Path(__file__).with_name('sources.json').read_text())
    sources = {}
    for path, digest in pins.items():
        data = (root / path).read_bytes()
        require(hashlib.sha256(data).hexdigest() == digest, f'INV-02 source drift: {path}')
        content = data.decode()
        if path.startswith(VENDOR):
            # Match the main compiler pass for the imported legacy declarations.
            content = content.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.35;')
        sources[path] = {'content': content}
    request = {
        'language': 'Solidity',
        'sources': sources,
        'settings': {
            'viaIR': True,
            'evmVersion': 'osaka',
            'optimizer': {'enabled': True, 'runs': 0},
            'metadata': {'appendCBOR': False, 'bytecodeHash': 'none'},
            'remappings': [f'@openzeppelin/={VENDOR}openzeppelin/'],
            'outputSelection': {
                '*': {'': ['ast']},
                HARNESS: {'*': ['evm.bytecode.object', 'evm.methodIdentifiers']},
            },
        },
    }
    output = json.loads(subprocess.check_output(
        [solc, '--standard-json'], input=json.dumps(request), text=True, timeout=120))
    errors = [item['formattedMessage'] for item in output.get('errors', [])
              if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))
    return sources, output


def walk(node):
    if isinstance(node, dict):
        yield node
        for child in node.values():
            yield from walk(child)
    elif isinstance(node, list):
        for child in node:
            yield from walk(child)


def bind(sources, output):
    units = output['sources']
    contents = {entry['id']: sources[path]['content'].encode() for path, entry in units.items()}

    def source(node):
        start, length, file_id = map(int, node['src'].split(':'))
        return ' '.join(contents[file_id][start:start + length].decode().split())

    def member(path, name, contract=None, arity=None):
        nodes = units[path]['ast']['nodes']
        if contract is not None:
            nodes = next(node['nodes'] for node in nodes
                         if node['nodeType'] == 'ContractDefinition' and node['name'] == contract)
        hits = [node for node in nodes if node.get('name') == name and
                (arity is None or len(node['parameters']['parameters']) == arity)]
        require(len(hits) == 1, f'Expected one {name} in {path}')
        return hits[0]

    def references(caller):
        return Counter(node.get('referencedDeclaration') for node in walk(caller['body']))

    def edge(caller, callee, count=1):
        require(references(caller)[callee['id']] == count,
                f'Unexpected reference count from {caller["name"]} to {callee["name"]}')

    def contains(function, *statements):
        body = source(function['body'])
        for statement in statements:
            require(statement in body, f'Missing source binding in {function["name"]}: {statement}')

    inverse = member(INDEX, 'maximumHealthyPriceOf')
    backing = member(INDEX, 'repBackedAmount')
    required = member(INDEX, 'requiredRepOf')
    index = 'SecurityPoolCommitmentIndex'
    wrapper = member(INDEX, 'requiredRep', index)
    harness = member(HARNESS, 'maximumHealthyPrice', 'InspectableCommitmentIndex')
    bodies = [
        (inverse, '{ if (commitment == 0) return type(uint256).max; '
                  'return repBackedAmount(rep, multiplier, commitment); }'),
        (backing, '{ return Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, '
                  'multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor); }'),
        (required, "{ require(health >= SecurityPoolUtils.BPS_DENOMINATOR && price > 0, "
                   "'Invalid health or price'); uint256 base = Math.mulDiv(commitment, price, "
                   "SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil); base = Math.mulDiv(base, "
                   "multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil); "
                   "return Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil); }"),
        (wrapper, '{ return requiredRepOf(commitment, price, multiplier, health); }'),
        (harness, '{ return maximumHealthyPriceOf(rep, commitment, multiplier); }'),
    ]
    for function, expected in bodies:
        require(source(function['body']) == expected, f'Unexpected body of {function["name"]}')
        require(all(p['typeDescriptions']['typeString'] == 'uint256'
                    for group in ('parameters', 'returnParameters')
                    for p in function[group]['parameters']), f'Unexpected words in {function["name"]}')

    math = VENDOR + 'openzeppelin/contracts/utils/math/Math.sol'
    floor = member(math, 'mulDiv', 'Math', 3)
    ceiling = member(math, 'mulDiv', 'Math', 4)
    edge(backing, floor, 2)
    edge(required, ceiling, 3)
    edge(ceiling, floor)
    edge(inverse, backing)
    edge(harness, inverse)
    edge(wrapper, required)
    utils = STATO + 'SecurityPoolUtils.sol'
    for name, value, floor_count, required_count in (
        ('BPS_DENOMINATOR', BPS, 1, 3), ('PRICE_PRECISION', SCALE, 1, 1),
    ):
        constant = member(utils, name, 'SecurityPoolUtils')
        require(Decimal(constant['value']['value']) == value, f'Unexpected value of {name}')
        edge(backing, constant, floor_count)
        edge(required, constant, required_count)

    def production(contract, name):
        return member(STATO + contract + '.sol', name, contract)

    auction = 'SecurityPoolRepairAuction'
    engine = 'SecurityPoolUniformPriceRepairAuction'
    coordinator = 'SecurityPoolForkCoordinator'
    ledger = 'SecurityPoolCapitalLedger'
    repair = 'SecurityPoolCapitalRepairAuctionDelegate'
    lifecycle = 'SecurityPoolCapitalLifecycleDelegate'

    constructor = production(auction, '')
    edge(constructor, production(auction, '_gcd'))
    contains(constructor, 'repGrid = multiplier / _gcd(multiplier, SecurityPoolUtils.BPS_DENOMINATOR);',
             'inventoryAttoRep = inventory;')
    lot_floor = production(auction, '_lotFloor')
    edge(lot_floor, required)
    edge(lot_floor, member(math, 'ceilDiv', 'Math', 2))
    opening = production(auction, 'open')
    start = production(engine, 'startRepairAuction')
    edge(opening, start)
    contains(opening, 'engine.startRepairAuction(closesAt, lotAttoEth, targetLots, inventoryAttoRep, repGrid);')
    cap = member('contracts/Constants.sol', 'MAX_ATTO_REP', 'Constants')
    compiled_cap = Decimal(cap['value']['value'])
    require(compiled_cap == MAX_ATTO_REP, 'Unexpected value of MAX_ATTO_REP')
    edge(start, cap)
    contains(start, "require(inventoryAttoRep_ <= Constants.MAX_ATTO_REP, "
                    "'Auction REP inventory is outside the supported range');",
             "require(lotAttoEth_ > 0 && targetLots_ <= type(uint128).max / lotAttoEth_, "
             "'Auction ETH target is outside the supported range');",
             'inventoryAttoRep = inventoryAttoRep_;', 'lotAttoEth = lotAttoEth_;')

    collateral = 'contracts/Collateral.sol'
    transfer_rep = member('contracts/SafeERC20Ops.sol', 'safeTransfer', 'SafeERC20Ops')
    submit = production(auction, 'submitBid')
    register = production(engine, 'submitBid')
    edge(submit, register)
    edge(submit, member(collateral, 'pull', 'Collateral'))
    contains(submit, 'Collateral.pull(collateralToken, msg.sender, address(engine), lots * lotAttoEth);')
    contains(register, 'minimumAttoRepPerLot > 0 && minimumAttoRepPerLot % repGrid == 0',
             'collateralToken.balanceOf(address(this)) + withdrawnCollateral '
                       '>= depositedAttoEth + lots * lotAttoEth')

    create = production(coordinator, '_createBranchRepairAuctionIfNeeded')
    edge(production(coordinator, '_start'), create)
    edge(create, transfer_rep)
    contains(create, 'token.safeTransfer(address(repairAuction), inventoryAttoRep);')
    close = production(auction, 'finalize')
    finalize = production(engine, 'finalize')
    preview = production(engine, 'previewFinalization')
    edge(close, lot_floor)
    edge(close, finalize)
    edge(close, transfer_rep, 2)
    contains(close, 'result = engine.finalize(eligible ? targetLots : 0, floorAttoRepPerLot);',
             'repToken.safeTransfer(address(capital), result.soldAttoRep);',
             'uint256 remaining = inventoryAttoRep - result.soldAttoRep;')
    edge(finalize, preview)
    edge(finalize, member(collateral, 'send', 'Collateral'))
    contains(finalize, 'clearing = result;',
             'Collateral.send(collateralToken, controller, result.raisedAttoEth);')
    edge(preview, production(engine, '_fundedLots'))
    contains(preview, "require(maximumFilledLots <= targetLots, 'Auction raise limit exceeds its target');",
             'floorAttoRepPerLot % repGrid == 0',
             'result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);',
             'result.attoRepPerLot = Math.max(marginal, floorAttoRepPerLot);',
             'result.raisedAttoEth = result.filledLots * lotAttoEth;',
             'result.soldAttoRep = result.filledLots * result.attoRepPerLot;')

    accepted = production(engine, '_acceptedPrefix')
    bid = production(engine, 'previewBid')
    edge(bid, accepted, 2)
    contains(accepted, 'return Math.min(rawLots, clearing.filledLots);')
    edge(accepted, member(math, 'min', 'Math', 2))
    contains(bid, 'fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);',
             'fill.usedAttoEth = fill.filledLots * lotAttoEth;',
             'fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot;')
    bid_position = production(auction, 'bidPosition')
    edge(bid_position, bid)
    contains(bid_position, 'return BidPosition(fill.bidder, fill.filledLots);')
    settle = production(coordinator, '_settleBranchRepairAuction')
    edge(production(coordinator, '_finalize'), settle)
    edge(settle, close)
    install_cohort = production(ledger, 'installRepairAuctionCohort')
    edge(settle, install_cohort)
    contains(settle, '.installRepairAuctionCohort(address(repairAuction), result.filledLots, '
                     'result.attoRepPerLot, repairAuction.lotAttoEth());')
    install = production(repair, 'install')
    edge(install_cohort, install)
    edge(install, inverse)
    edge(install, member(INDEX, 'importPosition', index))
    contains(install, 'mulmod(repPerLot, SecurityPoolUtils.BPS_DENOMINATOR, multiplier) == 0',
             'uint256 principal = lots * repPerLot;',
             'uint256 commitment = lots * commitmentPerLot;',
             'repToken().balanceOf(address(this)) >= existing + principal + totalFreeAttoRep + retirementCashAttoRep',
             'uint256 threshold = maximumHealthyPriceOf(repPerLot, commitmentPerLot, multiplier);')
    materialize = production(repair, 'materializeBid')
    ledger_materialize = production(ledger, '_materializeRepairAuctionBid')
    edge(production(ledger, 'materializeRepairAuctionBids'), ledger_materialize)
    edge(ledger_materialize, materialize)
    edge(materialize, inverse)
    edge(materialize, member(INDEX, 'moveRepairAuctionShare', index))
    bid_interface = STATO + 'interfaces/ISecurityPoolRepairAuctionCapital.sol'
    edge(materialize, member(bid_interface, 'bidPosition', 'ISecurityPoolRepairAuctionCapital'))
    contains(materialize, 'uint256 principal = bid.filledLots * cohort.repPerLot;',
             'uint256 commitment = bid.filledLots * cohort.commitmentPerLot;')
    target_quote = production(lifecycle, '_requiredRep')
    set_target = production(lifecycle, 'setHealthTarget')
    edge(production(ledger, '_setHealthTarget'), set_target)
    edge(set_target, target_quote)
    edge(production(lifecycle, 'authorize'), target_quote)
    edge(production(lifecycle, 'withdrawPrincipal'), target_quote)
    edge(target_quote, required)
    edge(production(repair, 'previewCollateral'), required)
    print(f'INV-02 verified {len(sources)} source pins, arithmetic bodies, inventory cap and funding paths')
    return int(compiled_cap)


def check_fixtures(output, url):
    def rpc(method, *params):
        request = Request(url, json.dumps({
            'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params,
        }).encode(), {'Content-Type': 'application/json'})
        with urlopen(request, timeout=10) as response:
            result = json.load(response)
        require('error' not in result, f'{method}: {result.get("error")}')
        return result['result']

    artifacts = output['contracts'][HARNESS]
    deploy = artifacts['CommitmentIndexHarness']['evm']
    sender = rpc('eth_accounts')[0]
    tx = rpc('eth_sendTransaction', {
        'from': sender, 'data': '0x' + deploy['bytecode']['object'], 'gas': hex(15_000_000),
    })
    for _ in range(50):
        receipt = rpc('eth_getTransactionReceipt', tx)
        if receipt is not None:
            break
        time.sleep(0.1)
    require(receipt is not None and receipt['status'] == '0x1', 'Harness deployment failed')

    def call(address, artifact, signature, *args):
        selector = artifact['methodIdentifiers'][signature]
        result = rpc('eth_call', {
            'to': address, 'data': '0x' + selector + ''.join(f'{arg:064x}' for arg in args),
        }, 'latest')
        require(len(result) == 66, f'Expected one ABI word from {signature}: {result}')
        return int(result, 16)

    address = f"0x{call(receipt['contractAddress'], deploy, 'index()'):040x}"
    require(rpc('eth_getCode', address, 'latest') != '0x', 'Index clone was not deployed')
    index = artifacts['InspectableCommitmentIndex']['evm']

    def maximum(rep, commitment, multiplier):
        return call(address, index, 'maximumHealthyPrice(uint256,uint256,uint256)',
                    rep, commitment, multiplier)

    for multiplier in (10_001, 13_750, 17_500, 25_000):
        rep = 13 * (multiplier // gcd(multiplier, BPS))
        for commitment in (17, SCALE + 1):
            expected = (rep * BPS // multiplier) * SCALE // commitment
            for n in (1, 2, 7, 101):
                actual = maximum(n * rep, n * commitment, multiplier)
                require(actual == expected, f'Grid fixture M={multiplier}, K={commitment}, n={n}: {actual} != {expected}')
    # Both internal products can exceed uint256; the scaled quotients still fit.
    rep = WORD_MAX // 2
    require(maximum(rep, SCALE, BPS) == maximum(2 * rep, 2 * SCALE, BPS) == rep,
            'Wide-product grid fixture failed')
    # Full inventory, with a bid partially filled at the end of the winning prefix.
    rep = MAX_ATTO_REP // 4
    filled, before, requested = 4, 2, 4
    won = min(before + requested, filled) - min(before, filled)
    require(filled * rep == MAX_ATTO_REP and won == 2, 'Capped fill fixture setup differs')
    require(maximum(rep, 1, 1) == maximum(won * rep, won, 1) == rep * BPS * SCALE,
            'Capped winner price fixture failed')

    def quote(commitment, health):
        return call(address, index, 'requiredRep(uint256,uint256,uint256,uint256)',
                    commitment, SCALE, 20_000, health)

    require(maximum(2, 1, 20_000) == maximum(4, 2, 20_000) == SCALE,
            'Protocol-floor price of witness lots differs')
    require((quote(1, BPS), quote(2, BPS)) == (2, 4), 'Protocol-floor witness differs')
    single, double = quote(1, 11_000), quote(2, 11_000)
    require((single, double) == (3, 5) and double < 2 * single, 'Owner-target witness differs')
    print('INV-02 deployed fixtures passed for scale invariance and owner-target rounding')


if __name__ == '__main__':
    source_contents, compiled = compile_sources(Path(sys.argv[1]), sys.argv[2])
    cap = bind(source_contents, compiled)
    Path(sys.argv[4]).write_text(f'import GridPrice\nexample : Inv02.Current.maxAttoRep = {cap} := rfl\n')
    check_fixtures(compiled, sys.argv[3])
