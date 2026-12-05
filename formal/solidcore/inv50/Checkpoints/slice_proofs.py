"""Extract independent arithmetic declarations verbatim from current proofs."""

from pathlib import Path
import sys


def section(path, start, end):
    return path.read_text().split(start, 1)[1].split(end, 1)[0]


root = Path(sys.argv[1])
quote = root / 'inv50/Current/PurchaseAccounting.lean'
Path('PurchaseQuote.lean').write_text(
    'import PeriodFee\nnamespace Inv50.Current\n'
    + section(quote, 'namespace Inv50.Current\n', 'theorem ceiling_and_minimum ')
    + 'theorem idleCapacityIndependence ' + section(quote, 'theorem idleCapacityIndependence ', 'open Inv08 ')
    + '\nend Inv50.Current\n'
)
carry = root / 'inv17/OneResolutionFee/OneResolutionFee.lean'
Path('FeeCarry.lean').write_text(
    'import PinnedProjection\nnamespace OneResolutionFee\n'
    + 'def ceilDiv ' + section(carry, 'def ceilDiv ', '\ndef requested ')
    + '\ntheorem ceil_lower ' + section(carry, 'theorem ceil_lower ', '\ntheorem request_rounding ')
    + '\ndef scaledFee ' + section(carry, 'def scaledFee ', '\ntheorem floor_at_improved_index')
    + '\nend OneResolutionFee\n'
)
