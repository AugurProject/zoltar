"""Project the opening state and funding expressions after INV-66 verifies the source closure."""

import re
import sys
from pathlib import Path


def source(name):
    raw = (Path(sys.argv[1]) / 'solidity/contracts/statoblast' / f'{name}.sol').read_text()
    return re.sub(r'//[^\n]*', '', raw)


def check(name, actual, expected):
    if ' '.join(actual.split()) != ' '.join(expected.split()):
        raise SystemExit(f'Unexpected opening source: {name}')


def function(contract, name):
    declaration = re.search(rf'^\tfunction {name}\b.*?^\t\}}', contract, re.M | re.S)
    if declaration is None:
        raise SystemExit(f'Missing opening source: {name}')
    return declaration.group()


book = source('SecurityPoolSettlementBook')
create = function(book, 'createBook')
target = re.search(r'FundingTarget\(([0-9]+), ([0-9]+)\)', create)
if target is None:
    raise SystemExit('Missing createBook funding target')
numerator, denominator = map(int, target.groups())
check('createBook', create, f'''
    function createBook(uint48 securityPoolTimestamp) external onlySecurityPool returns (uint64 bookId) {{
        bookId = ++lastBookId;
        fundingTargets[bookId] = FundingTarget({numerator}, {denominator});
        books[bookId].securityPoolTimestamp = securityPoolTimestamp;
        _setFeeMode(books[bookId], false);
        emit BookCreated(bookId, 0, 0, 0);
    }}
''')
check('_setFeeMode', function(book, '_setFeeMode'), '''
    function _setFeeMode(Book storage book, bool funded) private {
        uint48 feeClockTimestamp = _feeTimestamp(book);
        uint256 elapsed = book.feeModeRoot == 0 ? 0 : _fundedSeconds(book, feeClockTimestamp);
        feeModes[++lastFeeModeId] = FeeMode(elapsed, feeClockTimestamp, funded);
        book.feeModeRoot = tree.set(book.feeModeRoot, feeClockTimestamp, lastFeeModeId);
    }
''')
check('_feeTimestamp', function(book, '_feeTimestamp'), '''
    function _feeTimestamp(Book storage book) private view returns (uint48) {
        return book.securityPoolTimestamp + book.feeTimeOffset;
    }
''')

state = source('SecurityPoolSettlementState')
for declaration in (
    'uint64 public lastBookId;',
    'mapping(uint64 => Book) public books;',
    'mapping(uint64 => uint256) internal feeRemainders;',
    'mapping(uint64 => FundingTarget) internal fundingTargets;',
):
    if declaration not in state:
        raise SystemExit(f'Missing opening storage declaration: {declaration}')
book_type = re.search(r'struct Book \{([^}]*)\}', state)
if book_type is None or any(field not in book_type[1] for field in (
    'uint256 cashAttoEth;', 'uint256 units;', 'uint64 feeModeRoot;', 'uint48 feeTimeOffset;',
)):
    raise SystemExit('Missing opening Book fields')
target_type = re.search(r'struct FundingTarget \{[^}]*\}', state)
check('FundingTarget', target_type.group() if target_type else '', '''
    struct FundingTarget { uint256 numerator; uint256 denominator; }
''')

pricing = source('SecurityPoolSettlementPricing')
check('_book', function(pricing, '_book'), '''
    function _book(uint64 bookId) internal view returns (Book storage book) {
        require(bookId != 0 && bookId <= lastBookId, 'Unknown settlement book');
        return books[bookId];
    }
''')
check('pricing requiredCash', function(pricing, 'requiredCash'), '''
    function requiredCash(uint64 bookId) public view returns (uint256) {
        Book storage book = _book(bookId);
        FundingTarget storage target = fundingTargets[bookId];
        return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, feeRemainders[bookId]);
    }
''')
check('isCashFunded', function(pricing, 'isCashFunded'), '''
    function isCashFunded(uint64 bookId) public view returns (bool) {
        return _book(bookId).cashAttoEth >= requiredCash(bookId);
    }
''')
math = source('SecurityPoolSettlementMath')
check('math requiredCash', function(math, 'requiredCash'), '''
    function requiredCash(uint256 units, uint256 numerator, uint256 denominator, uint256 remainder) internal pure returns (uint256) {
        return Math.ceilDiv(Math.mulDiv(units, numerator, denominator, Math.Rounding.Ceil) + remainder, SCALE);
    }
''')
oz_math = source('openOracle/openzeppelin/contracts/utils/math/Math')
check('Math.ceilDiv', function(oz_math, 'ceilDiv'), '''
    function ceilDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        if (b == 0) {
            Panic.panic(Panic.DIVISION_BY_ZERO);
        }
        unchecked {
            return SafeCast.toUint(a > 0) * ((a - 1) / b + 1);
        }
    }
''')

print(f'''namespace Inv05.Current
def openingNumerator : Nat := {numerator}
def openingDenominator : Nat := {denominator}
end Inv05.Current''')
