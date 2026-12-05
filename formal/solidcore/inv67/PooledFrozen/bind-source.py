"""Bind the shared maturity tranche and reuse the audited frozen route."""

import runpy
import sys
from pathlib import Path


def main(repo, compiler):
    book = repo / 'solidity/contracts/statoblast/SecurityPoolSettlementBook.sol'
    source = ' '.join(book.read_text().split())
    checks = {
        'freezeMatured': ('return _freezeMatured(bookId, book, securityPoolTimestamp, true);',),
        '_freezeMatured': (
            'if (securityPoolTimestamp <= book.minimumFinalAfter) return 0;',
            'maturities.prefix(book.finalityRoot, securityPoolTimestamp - 1);',
            'units = prefix - book.finalizedUnitsPrefix;',
            'book.finalizedUnitsPrefix = prefix;',
            'if (units == 0) return 0;',
            '_reserveClaim(bookId, book, units, carryDust);',
            'frozenHistory.append(book.frozenRoot, securityPoolTimestamp - 1, frozenBookId);',
        ),
        'redeem': (
            'SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
            'FrozenBook storage frozen = frozenBooks[frozenBookId];',
            'frozen.units -= unitsBurned;',
            'state.units -= unitsBurned;',
            'state.outcomeSupplyAttoShares -= outcomeShares;',
            '_storeQuestion(bookId, questionId, state, 0);',
        ),
    }
    for member, clauses in checks.items():
        _, found, body = source.partition(f'function {member}(')
        if not found:
            raise SystemExit(f'Missing {member}')
        body = body.split('function ', 1)[0]
        for clause in clauses:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'{member} missing ordered clause: {clause}')

    frozen = Path(__file__).resolve().parents[1] / 'Frozen' / 'bind-source.py'
    runpy.run_path(str(frozen))['main'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
