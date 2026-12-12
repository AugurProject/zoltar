"""Check the frozen quote route and reuse the audited maturity binding."""

import runpy
import subprocess
import sys
from pathlib import Path


def main(repo, compiler):
    baseline = '4e35331bccf864d51559617cd82986ab517b20bc'
    book_path = 'solidity/contracts/statoblast/SecurityPoolSettlementBook.sol'
    for path in (book_path, 'docs/reference/invariants.html'):
        expected = subprocess.check_output(['git', 'show', f'{baseline}:{path}'], cwd=repo)
        if (repo / path).read_bytes() != expected:
            raise SystemExit(f'{path} differs from {baseline}')

    book = ' '.join((repo / book_path).read_text().split())
    quote = book.split('function _quoteRedemption(', 1)[1].split('function ', 1)[0]
    for clause in (
        'unitsBurned = SettlementMath.unitsForRedeemedShares(state.units, state.outcomeSupplyAttoShares, outcomeShares);',
        'FrozenBook storage frozen = frozenBooks[frozenBookId];',
        'if (frozen.sourceBookId != bookId) return (0, 0);',
        'return (SettlementMath.cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned), _descaled(unitsBurned));',
    ):
        _, found, quote = quote.partition(clause)
        if not found:
            raise SystemExit(f'Missing ordered frozen quote clause: {clause}')

    maturity = Path(__file__).resolve().parents[1] / 'Maturity' / 'bind-source.py'
    runpy.run_path(str(maturity))['main'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
