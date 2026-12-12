"""Type-check the pinned settlement import closure and check the proof's source projection."""

import json
import posixpath
import re
import subprocess
import sys
from pathlib import Path

BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'
STATOBLAST = 'contracts/statoblast/'
OZ = STATOBLAST + 'openOracle/openzeppelin/contracts/'
BOOK = 'SecurityPoolSettlementBook'
PRICING = 'SecurityPoolSettlementPricing'
MATH = 'SecurityPoolSettlementMath'
WRITER = 'SecurityPoolSettlementWriter'


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def verify(repo, compiler):
    def pinned(path):
        actual = (repo / path).read_bytes()
        expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=repo)
        require(actual == expected, f'{path} differs from {BASELINE}')
        return actual.decode()

    catalog = pinned('docs/reference/invariants.html')
    require('id="inv-66"' in catalog, 'Missing INV-66 catalog entry')
    sources = {}
    pending = [STATOBLAST + BOOK + '.sol']
    while pending:
        key = pending.pop()
        if key in sources:
            continue
        physical = key.replace('@openzeppelin/contracts/', OZ, 1)
        contents = pinned('solidity/' + physical)
        # The main compiler profile compiles the oracle's exact 0.8.28 pragma as 0.8.39.
        if physical.startswith(STATOBLAST + 'openOracle/'):
            contents = contents.replace('pragma solidity 0.8.28;', 'pragma solidity 0.8.39;', 1)
        sources[key] = contents
        for path in re.findall(r'\bimport\b[^;]*?["\']([^"\']+)["\']\s*;', contents):
            name = posixpath.normpath(posixpath.join(posixpath.dirname(key), path)) if path.startswith('.') else path
            pending.append(name)

    version = subprocess.check_output([compiler, '--version'], text=True)
    require('Version: 0.8.39+commit.ce47f2c8.' in version, version)
    request = {
        'language': 'Solidity',
        'sources': {key: {'content': value} for key, value in sources.items()},
        'settings': {'outputSelection': {'*': {'': ['ast']}}},
    }
    output = json.loads(subprocess.check_output(
        [compiler, '--standard-json'], input=json.dumps(request), text=True
    ))
    errors = [item['formattedMessage'] for item in output.get('errors', []) if item['severity'] == 'error']
    require(not errors, '\n'.join(errors))

    files = {entry['id']: key for key, entry in output['sources'].items()}
    contracts = {
        node['name']: node['nodes']
        for entry in output['sources'].values() for node in entry['ast']['nodes']
        if node['nodeType'] == 'ContractDefinition'
    }

    def member(contract, name, arity=None):
        node, = (node for node in contracts[contract] if node.get('name') == name
                 and (arity is None or len(node['parameters']['parameters']) == arity))
        return node

    def fragment(node):
        start, length, file_id = map(int, node['src'].split(':'))
        source = sources[files[file_id]].encode()[start:start + length].decode()
        source = re.sub(r'//[^\n]*', '', source)
        return ' '.join(source.split())

    def check(contract, name, *clauses, arity=None):
        node = member(contract, name, arity)
        remaining = fragment(node['body'])
        for clause in clauses:
            _, found, remaining = remaining.partition(clause)
            require(found, f'{contract}.{name} missing ordered clause: {clause}')
        return node

    def walk(node):
        if isinstance(node, dict):
            yield node
            for value in node.values():
                yield from walk(value)
        elif isinstance(node, list):
            for value in node:
                yield from walk(value)

    def connects(caller, *callees):
        references = {node.get('referencedDeclaration') for node in walk(caller['body'])}
        for callee in callees:
            require(callee['id'] in references, f"{caller['name']} does not resolve {callee['name']}")

    scale = member(MATH, 'SCALE')
    require(fragment(scale['value']) == '1e9', 'Unexpected SettlementMath.SCALE')
    require(member(PRICING, 'UNIT_SCALE')['value']['referencedDeclaration'] == scale['id'],
            'Pricing UNIT_SCALE does not resolve to SettlementMath.SCALE')
    floor = member('Math', 'mulDiv', 3)
    ceiling = check('Math', 'mulDiv',
                    'return mulDiv(x, y, denominator) + SafeCast.toUint(unsignedRoundsUp(rounding) && mulmod(x, y, denominator) > 0);',
                    arity=4)
    connects(ceiling, floor, check('Math', 'unsignedRoundsUp', 'return uint8(rounding) % 2 == 1;'))
    rounding = member('Math', 'Rounding')
    require([item['name'] for item in rounding['members']][:2] == ['Floor', 'Ceil'],
            'Unexpected Floor/Ceil enum values')

    net = check(MATH, 'netCash', 'return cash * SCALE - remainder;')
    bought = check(MATH, 'mintUnits', 'if (cash == 0) return 0;', 'if (units == 0) return cash * SCALE;',
                   "require(net != 0, 'Settlement backing exhausted');",
                   'added = Math.mulDiv(cash * SCALE, units, net);',
                   "require(added != 0 && Math.mulDiv(added, net, units) >= (cash - 1) * SCALE, 'Settlement purchase below unit precision');")
    connects(bought, floor)
    value = check(MATH, 'scaledValue', 'return weight == 0 || units == 0 ? 0 : Math.mulDiv(weight, net, units);')
    connects(value, floor)
    raw = check(MATH, 'rawValue',
                'return weight == 0 || units == 0 ? 0 : Math.mulDiv(weight, net, units * SCALE, rounding);')
    connects(raw, ceiling)
    burn = check(MATH, 'unitsForRedeemedShares',
                 'return burnedShares == supply ? units : Math.mulDiv(units, burnedShares, supply);')
    connects(burn, floor)
    payout = check(MATH, 'cashForUnits', 'if (burned == 0) return 0;',
                   'return burned == units ? cash : rawValue(burned, netCash(cash, remainder), units, Math.Rounding.Floor);')
    connects(payout, net, raw)

    book_net = check(PRICING, '_netCash', 'return SettlementMath.netCash(book.cashAttoEth, feeRemainders[bookId]);')
    connects(book_net, net)
    priced = check(PRICING, '_mintUnits',
                   "require(cash < AMOUNT_BOUND - book.cashAttoEth, 'Settlement cash too large');",
                   'added = SettlementMath.mintUnits(cash, book.units, _netCash(bookId, book));',
                   "require(added < AMOUNT_BOUND - book.units, 'Settlement units too large');")
    connects(priced, bought, book_net)
    quote = check(PRICING, '_quoteMint',
                  "require(isCashFunded(bookId), 'Settlement in runoff');",
                  '(state, frozenBookId) = scaledQuestion(bookId, questionId);',
                  "require(frozenBookId == 0 && state.finalAfter == 0, 'Settlement mint closed');",
                  'uint256 addedUnits = _mintUnits(bookId, book, cashAttoEth);',
                  "if (state.outcomeSupplyAttoShares == 0) { require(state.units == 0, 'Outcome accounting mismatch'); return (cashAttoEth, state, addedUnits); }",
                  'uint256 value = SettlementMath.scaledValue(state.units, _netCash(bookId, book), book.units);',
                  "require(Math.mulDiv(value, EXCHANGE_RATE_SCALE / UNIT_SCALE, state.outcomeSupplyAttoShares) >= minimumOutcomeExchangeRate(), 'Outcome exchange below minimum');",
                  'outcomeShares = Math.mulDiv(addedUnits, state.outcomeSupplyAttoShares, state.units);',
                  'creditedUnits = Math.mulDiv(outcomeShares, state.units, state.outcomeSupplyAttoShares, Math.Rounding.Ceil);')
    connects(quote, priced, value, book_net, floor, ceiling, member(PRICING, 'scaledQuestion'))
    connects(check(PRICING, 'quoteMint', '(outcomeShares, , ) = _quoteMint(bookId, questionId, cashAttoEth);'), quote)
    # The minimum exchange rate is clone word 1 of the book's binding and cannot change.
    check(BOOK, 'minimumOutcomeExchangeRate', 'return SecurityPoolBoundClones.word(1, BINDING_WORDS);')
    check(BOOK, 'scaledQuestion', 'questionMap.get(book.questionRoot, questionId)',
          'state = _materializeFees(book, stored.question);', 'frozenBookId = _frozenBookId(book, stored);')
    escrow = check(PRICING, '_escrowFees', 'if (cashAttoEth == 0) return;',
                   'book.cashAttoEth -= cashAttoEth;', 'book.feeCashAttoEth += cashAttoEth;',
                   'emit AggregateFeesAccrued(bookId, book.securityPoolTimestamp, cashAttoEth);')
    carry = check(PRICING, '_carryDust', 'uint256 carry = feeRemainders[bookId] + dust;',
                  '_escrowFees(bookId, book, carry / UNIT_SCALE);', 'feeRemainders[bookId] = carry % UNIT_SCALE;')
    connects(carry, escrow)
    constructor, = (node for node in contracts[BOOK] if node.get('kind') == 'constructor')
    require('writer = new SecurityPoolSettlementWriter();' in fragment(constructor['body']),
            'Unexpected settlement writer construction')
    delegate = check('DelegateCall', 'invoke', '(success, returnData) = target.delegatecall(callData);',
                     'if (!success) bubbleRevert(returnData);')
    store = check(BOOK, '_storeQuestion', 'abi.encodeCall(SecurityPoolSettlementWriter.writeQuestion, (bookId, questionId, state, frozenBookId))')
    connects(store, delegate, check(WRITER, 'writeQuestion', 'questionStates[stateId] = StoredQuestionState({question: state,',
                          'book.questionRoot = questionMap.set(book.questionRoot, questionId, stateId);'))
    mint = check(BOOK, 'mint', '_accrueFees(bookId, book, securityPoolTimestamp);',
                 "require(cashAttoEth > 0, 'Zero settlement funding');",
                 '(outcomeShares, state, creditedUnits) = _quoteMint(bookId, questionId, cashAttoEth);',
                 "require(outcomeShares > 0, 'Insufficient outcome shares');",
                 'book.units == 0 ? 0 : cashAttoEth * UNIT_SCALE - Math.mulDiv(creditedUnits, _netCash(bookId, book), book.units, Math.Rounding.Ceil);',
                 'state.units += creditedUnits;', 'state.outcomeSupplyAttoShares += outcomeShares;',
                 'book.cashAttoEth += cashAttoEth;', 'book.units += creditedUnits;',
                 '_carryDust(bookId, book, dust);', '_storeQuestion(bookId, questionId, state, 0);')
    connects(mint, quote, book_net, ceiling, carry, store)
    clear = check(BOOK, '_clearEmptyBook', 'if (book.units != 0) return;', 'feeRemainders[bookId] = 0;')
    release = check(BOOK, '_releaseUnits', 'if (units == book.units) cashAttoEth = book.cashAttoEth;',
                    'uint256 value = SettlementMath.scaledValue(units, _netCash(bookId, book), book.units);',
                    'cashAttoEth = value / UNIT_SCALE;',
                    'if (carryDust && isCashFunded(bookId)) _carryDust(bookId, book, value % UNIT_SCALE);',
                    'book.cashAttoEth -= cashAttoEth;', 'book.units -= units;', '_clearEmptyBook(bookId, book);')
    funded = check(PRICING, 'isCashFunded', 'return _book(bookId).cashAttoEth >= requiredCash(bookId);')
    connects(release, value, book_net, carry, clear, funded)
    reserve = check(BOOK, '_reserveClaim', 'uint256 cashAttoEth = _releaseUnits(bookId, book, units, carryDust);',
                    'frozenBooks[frozenBookId] = FrozenBook(cashAttoEth, units, bookId);')
    connects(reserve, release)
    finalize = check(BOOK, '_finalizeQuestion',
                     'if (!_isMature(book, state.finalAfter, book.securityPoolTimestamp) || state.units == 0) return 0;',
                     'frozenBookId = _reserveClaim(bookId, book, state.units, true);',
                     '_storeQuestion(bookId, questionId, state, frozenBookId);')
    connects(finalize, reserve, store)
    redeem = check(BOOK, 'redeem',
                   'if (!book.isSealed) _accrueFees(bookId, book, securityPoolTimestamp);',
                   '(Question memory state, uint64 frozenBookId) = scaledQuestion(bookId, questionId);',
                   'if (!book.isSealed && frozenBookId == 0) frozenBookId = _finalizeQuestion(bookId, book, questionId, state);',
                   "require(outcomeShares > 0 && outcomeShares <= state.outcomeSupplyAttoShares, 'Invalid outcome burn');",
                   'unitsBurned = SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
                   "if (frozenBookId == 0) { require(!book.isSealed, 'Use child settlement book');",
                   'cashAttoEth = _releaseUnits(bookId, book, unitsBurned, true);',
                   "require(frozen.sourceBookId == bookId, 'Use source final claim');",
                   'cashAttoEth = SettlementMath.cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned);',
                   'frozen.cashAttoEth -= cashAttoEth;', 'frozen.units -= unitsBurned;',
                   'state.units -= unitsBurned;', 'state.outcomeSupplyAttoShares -= outcomeShares;',
                   '_storeQuestion(bookId, questionId, state, 0);', 'unitsBurned = _descaled(unitsBurned);')
    for entry in (mint, redeem):
        require([item['modifierName']['name'] for item in entry['modifiers']] == ['onlySecurityPool'],
                f"Unexpected caller guard on {entry['name']}")
    connects(redeem, member(BOOK, 'scaledQuestion'), finalize, burn, release, payout, store)
    coefficient, exponent = map(int, fragment(scale['value']).split('e'))
    print(f"namespace Inv66\ndef scale : Nat := {coefficient * 10**exponent}\nend Inv66")


if __name__ == '__main__':
    verify(Path(sys.argv[1]), sys.argv[2])
