"""Pin exact fee-counter writes and their ordering on the public settlement routes."""
from pathlib import Path
import re
import subprocess
import sys

repo = Path(sys.argv[1])
revision = '4e35331bccf864d51559617cd82986ab517b20bc'
sources = {}
for name in ('SecurityPoolSettlementPricing', 'SecurityPoolSettlementBook', 'SecurityPoolSettlement'):
    path = f'solidity/contracts/statoblast/{name}.sol'
    data = (repo / path).read_bytes()
    if data != subprocess.check_output(['git', 'show', f'{revision}:{path}'], cwd=repo):
        raise SystemExit(f'Source differs from {revision}: {path}')
    sources[name] = re.sub(r'/\*.*?\*/|//[^\n]*', '', data.decode(), flags=re.S)

def body(name, func):
    tail = sources[name].split(f'function {func}(', 1)[1].split('{', 1)[1]
    depth = 1
    for i, char in enumerate(tail):
        depth += (char == '{') - (char == '}')
        if depth == 0:
            return ' '.join(tail[:i].split())
    raise SystemExit(f'Unterminated {func}')

pricing, book, custody = sources
exact = {
    (pricing, '_carryDust'): '''uint256 carry = feeRemainders[bookId] + dust;
        _escrowFees(bookId, book, carry / UNIT_SCALE); feeRemainders[bookId] = carry % UNIT_SCALE;''',
    (pricing, '_escrowFees'): '''if (cashAttoEth == 0) return; book.cashAttoEth -= cashAttoEth;
        book.feeCashAttoEth += cashAttoEth; emit AggregateFeesAccrued(bookId, book.securityPoolTimestamp, cashAttoEth);''',
    (book, 'collectFees'): '''Book storage book = _book(bookId);
        require(cashAttoEth <= book.feeCashAttoEth, 'Fee escrow insufficient'); book.feeCashAttoEth -= cashAttoEth;''',
    # Main owes collected fees to the universe's capital ledger, which withdraws them.
    (custody, '_collectFees'): '''uint256 feesAttoEth;
        (snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp, , ) = ledger.totals(bookId);
        if (feesAttoEth == 0) return snapshot; require(msg.sender == services, 'Uncollected settlement fees');
        ledger.collectFees(bookId, feesAttoEth); universes[universeId].owedCapitalFeesAttoEth += feesAttoEth;
        snapshot.earnedFeesAttoEth = feesAttoEth;''',
    (custody, 'withdrawCapitalFees'): '''uint256 amount = universes[universeId].owedCapitalFeesAttoEth; if (amount == 0) return;
        require(msg.sender == address(securityPool().capitalLedger(universeId)), 'Only universe capital ledger');
        _payCapitalFees(universeId, amount);''',
    (custody, '_payCapitalFees'): '''universes[universeId].owedCapitalFeesAttoEth = 0; Collateral.send(collateralToken(), msg.sender, amount);''',
}
for (contract, function), code in exact.items():
    if body(contract, function) != ' '.join(code.split()):
        raise SystemExit(f'Unexpected counter operations in {contract}.{function}')
for name, operation in [('mint', 'ledger.mint('), ('redeem', 'ledger.redeem('),
                        ('checkpointQuestion', 'ledger.finalizeQuestion('), ('replaceFeeStream', 'ledger.replaceFeeStream(')]:
    route = body(custody, name)
    if not 0 <= route.find(operation) < route.find('_collectFees(source.universeId, bookId)'):
        raise SystemExit(f'Missing post-operation collection in {name}')
redeem = body(custody, 'redeem')
if not 0 <= redeem.find('_collectFees(source.universeId, bookId)') < redeem.find('Collateral.send(collateralToken(), recipient, cashAttoEth);'):
    raise SystemExit('Missing separate redemption payment')
print('Gross book escrow creation, collection, capital withdrawal and public-call order verified.')
