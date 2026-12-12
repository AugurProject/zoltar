"""Bind the current public raw-cash quote routes and their projection inputs."""

import re
import subprocess
import sys
from pathlib import Path


BASE = '4e35331bccf864d51559617cd82986ab517b20bc'


def main(repo):
    def contract(name):
        path = f'solidity/contracts/statoblast/{name}.sol'
        expected = subprocess.check_output(['git', 'show', f'{BASE}:{path}'], cwd=repo)
        if (repo / path).read_bytes() != expected:
            raise SystemExit(f'{path} differs from {BASE}')
        return re.sub(r'/\*.*?\*/|//[^\n]*', '', expected.decode(), flags=re.S)

    def check(source, member, *clauses):
        match = re.search(rf'\bfunction {member}\(', source)
        if match is None:
            raise SystemExit(f'Missing {member}')
        body = ' '.join(source[match.start():].split('function ', 2)[1].split())
        for clause in clauses:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'{member} missing ordered clause: {clause}')

    ledger = contract('QuestionLedger')
    root = contract('SecurityPool')
    engine = contract('SecurityPoolSettlement')
    book = contract('SecurityPoolSettlementBook')
    state = contract('SecurityPoolSettlementState')
    math = contract('SecurityPoolSettlementMath')

    # On main the ledger asks the settlement engine directly, without a root forwarder.
    check(ledger, 'attoSharesToAttoEth',
          'return securityPool().settlement().quoteRedemptionAt(address(this), amountAttoShares);')
    check(engine, '_question', 'source = questions[pool];',
          "require(source.registered, 'Unknown settlement question');",
          'bookId = universes[source.universeId].bookId;')
    check(engine, 'quoteRedemption', '= _question(pool);',
          '(cashAttoEth, ) = ledger.quoteRedemption(bookId, source.questionId, shares);')
    check(engine, 'quoteRedemptionAt', '= _question(pool);',
          'ISecurityPoolForkCoordinator clock = securityPool().forkController();',
          'clock.securityPoolTime(source.universeId);', 'securityPool().capitalLedger(source.universeId);',
          'capital.importing() ? securityPoolTimestamp',
          'clock.securityPoolTimeForNative(source.universeId, uint48(Math.min(capital.effectiveTime(), capital.priceValidUntil())));',
          '(cashAttoEth, ) = ledger.quoteRedemptionThrough(bookId, source.questionId, shares, securityPoolTimestamp, through);')
    check(engine, 'snapshotQuestion', '= _question(pool);', 'ledger.totals(bookId);',
          'return _snapshot(source, bookId, snapshot);')
    check(engine, '_snapshot', 'ledger.scaledQuestion(bookId, source.questionId);',
          'if (frozenBookId != 0)', 'if (sourceBookId != bookId) return snapshot;',
          'if (state.outcomeSupplyAttoShares != 0)',
          'ledger.quoteRedemption(bookId, source.questionId, state.outcomeSupplyAttoShares);')
    check(book, 'scaledQuestion', 'state = _materializeFees(book, stored.question);',
          'frozenBookId = _frozenBookId(book, stored);')
    check(state, '_frozenBookId', 'stored.frozenBookId',
          'frozenHistory.ceiling(book.frozenRoot, stored.question.finalAfter)')
    check(book, '_materializeFees', 'if (state.feeRateAttoEthPerSecond == 0) return state;',
          'uint48 feeClockTimestamp = _feeTimestamp(book);',
          'if (end > state.feeStart)', 'state.units -=',
          '(_fundedSeconds(book, end) - _fundedSeconds(book, state.feeStart));')
    check(book, '_feeTimestamp', 'return book.securityPoolTimestamp + book.feeTimeOffset;')
    check(book, '_feeIntegral',
          'maturities.prefix(book.feeRateRoot, nativeTimestamp / feeEndGranularity);',
          'return (maturities.total(book.feeRateRoot) - endedRate) * nativeTimestamp + weightedEnds;')
    # Main reads the book and question once in the caller and passes them on.
    check(book, 'quoteRedemption', 'Book storage book = _book(bookId);',
          '(Question memory state, uint64 frozenBookId) = scaledQuestion(bookId, questionId);',
          'return _quoteRedemption(bookId, book, state, frozenBookId, outcomeShares, book.securityPoolTimestamp);')
    check(book, 'quoteRedemptionAt',
          'return quoteRedemptionThrough(bookId, questionId, outcomeShares, securityPoolTimestamp, securityPoolTimestamp);')
    check(book, 'quoteRedemptionThrough',
          'scaledQuestion(bookId, questionId);',
          'if (book.isSealed && frozenBookId == 0) return (0, 0);',
          'if (frozenBookId != 0) return _quoteRedemption(bookId, book, state, frozenBookId, outcomeShares, securityPoolTimestamp);',
          'securityPoolTimestamp >= book.securityPoolTimestamp && securityPoolTimestamp <= block.timestamp',
          'uint256 cash = book.cashAttoEth;', 'uint256 units = book.units;',
          'uint256 remainder = feeRemainders[bookId];', 'uint48 previousFeeTime = _feeTimestamp(book);',
          'uint48(Math.max(book.securityPoolTimestamp, Math.min(securityPoolTimestamp, feeThrough))) + book.feeTimeOffset;',
          '.funded && nextFeeTime > previousFeeTime',
          '_feeIntegral(book, nextFeeTime) - _feeIntegral(book, previousFeeTime);',
          'SettlementMath.feeCash(fees, _netCash(bookId, book), units, remainder);',
          'cash -= cashFees;', 'units -= fees;', 'remainder = nextRemainder;',
          'uint48 end = uint48(Math.min(nextFeeTime, state.feeEnd));',
          'if (end > previousFeeTime) state.units -= state.feeRateAttoEthPerSecond * (end - previousFeeTime);',
          'if (state.outcomeSupplyAttoShares == 0) return (0, 0);',
          'require(outcomeShares <= state.outcomeSupplyAttoShares,',
          'SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
          '_redemptionCash(cash, units, remainder, state.units, burned, _isMature(book, state.finalAfter, securityPoolTimestamp))')
    check(book, '_quoteRedemption',
          'if (state.outcomeSupplyAttoShares == 0) return (0, 0);',
          'require(outcomeShares <= state.outcomeSupplyAttoShares,',
          'if (outcomeShares == 0) return (0, 0);',
          'SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
          '!book.isSealed && _isMature(book, state.finalAfter, securityPoolTimestamp)',
          'if (frozen.sourceBookId != bookId) return (0, 0);',
          'SettlementMath.cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned)')
    check(book, '_redemptionCash',
          'if (mature)', 'SettlementMath.cashForUnits(cash, units, remainder, questionUnits);',
          'return SettlementMath.cashForUnits(reserved, questionUnits, 0, burned);',
          'return SettlementMath.cashForUnits(cash, units, remainder, burned);')
    check(book, '_isMature',
          'return deadline != 0 && deadline < securityPoolTimestamp && book.minimumFinalAfter < securityPoolTimestamp;')
    check(math, 'unitsForRedeemedShares',
          'return burnedShares == supply ? units : Math.mulDiv(units, burnedShares, supply);')
    check(math, 'feeCash', 'scaledValue(fees, net, units) + remainder;',
          'return (earned / SCALE, earned % SCALE);')
    check(math, 'cashForUnits', 'if (burned == 0) return 0;',
          'return burned == units ? cash : rawValue(burned, netCash(cash, remainder), units, Math.Rounding.Floor);')


if __name__ == '__main__':
    main(Path(sys.argv[1]))
