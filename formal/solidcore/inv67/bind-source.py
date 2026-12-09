"""Bind the active quote, funding and clock branches used by INV-67."""

import re
import runpy
import subprocess
import sys
from pathlib import Path


def main(repo, compiler):
    inv66 = runpy.run_path(str(Path(__file__).resolve().parents[1] / 'inv66' / 'bind-source.py'))
    baseline = inv66['BASELINE']

    def pinned(path):
        actual = (repo / path).read_bytes()
        expected = subprocess.check_output(['git', 'show', f'{baseline}:{path}'], cwd=repo)
        if actual != expected:
            raise SystemExit(f'{path} differs from {baseline}')
        return actual.decode()

    def clauses(contract, function, *expected):
        source = pinned(f'solidity/contracts/statoblast/SecurityPoolSettlement{contract}.sol')
        start = source.index(f'function {function}(')
        end = source.find('\n\tfunction ', start + 1)
        body = source[start:] if end == -1 else source[start:end]
        body = ' '.join(re.sub(r'//[^\n]*', '', body).split())
        for clause in expected:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'{contract}.{function} missing ordered clause: {clause}')

    catalog = pinned('docs/reference/invariants.html')
    entry = catalog.split('id="inv-67"', 1)[1].split('</details>', 1)[0]
    if not all(text in entry for text in ('No profit from complete-set round trips',
                                          'withdrawn collateral plus the redemption value')):
        raise SystemExit('Unexpected INV-67 catalogue entry')

    # Main reads the book and question in the caller and passes them to _quoteRedemption.
    clauses('Book', 'quoteRedemption', 'Book storage book = _book(bookId);',
            '(Question memory state, uint64 frozenBookId) = scaledQuestion(bookId, questionId);',
            'return _quoteRedemption(bookId, book, state, frozenBookId, outcomeShares, book.securityPoolTimestamp);')
    clauses('Book', '_quoteRedemption',
            'if (state.outcomeSupplyAttoShares == 0) return (0, 0);',
            "require(outcomeShares <= state.outcomeSupplyAttoShares, 'Invalid outcome burn');",
            'if (outcomeShares == 0) return (0, 0);',
            'unitsBurned = SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
            'if (frozenBookId == 0) {',
            'cashAttoEth = _redemptionCash(book.cashAttoEth, book.units, feeRemainders[bookId], state.units, unitsBurned, !book.isSealed && _isMature(book, state.finalAfter, securityPoolTimestamp));')
    clauses('Book', '_redemptionCash',
            'if (mature) {', 'return SettlementMath.cashForUnits(reserved, questionUnits, 0, burned); }',
            'return SettlementMath.cashForUnits(cash, units, remainder, burned);')
    clauses('Book', '_accrueFees',
            'uint48 previousFeeTime = _feeTimestamp(book);',
            'uint48 nextFeeTime = securityPoolTimestamp + book.feeTimeOffset;',
            'nextFeeTime > previousFeeTime', '_chargeFees(')
    clauses('Book', '_clearEmptyBook',
            'if (book.units != 0) return;', 'feeRemainders[bookId] = 0;',
            'fundingTargets[bookId] = FundingTarget(1, 1);')
    clauses('Pricing', 'requiredCash',
            'return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, feeRemainders[bookId]);')
    clauses('Pricing', 'isCashFunded', 'return _book(bookId).cashAttoEth >= requiredCash(bookId);')
    clauses('Math', 'requiredCash',
            'return Math.ceilDiv(Math.mulDiv(units, numerator, denominator, Math.Rounding.Ceil) + remainder, SCALE);')

    # Type-check current Solidity and extract the same scale used by the
    # imported arithmetic lemmas. All paths above are in that closure.
    inv66['verify'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
