"""Bind the public ordinary path's transfer operands and share balance writes."""

import re
import runpy
import subprocess
import sys
from pathlib import Path
try:
    import pr3_reviewed as PR3
except ImportError:
    sys.path.insert(0, str(next((p for p in Path(__file__).resolve().parents
                                 if (p / 'inv-pr3/pr3_reviewed.py').is_file()), Path('formal/solidcore'))
                            / 'inv-pr3'))
    import pr3_reviewed as PR3


BASELINE = '4e35331bccf864d51559617cd82986ab517b20bc'


def main(repo, compiler):
    def source(path):
        actual = (repo / path).read_bytes()
        expected = subprocess.check_output(['git', 'show', f'{BASELINE}:{path}'], cwd=repo)
        if not PR3.matches(path, expected, actual):
            raise SystemExit(f'{path} differs from {BASELINE}')
        return ' '.join(re.sub(r'/\*.*?\*/|//[^\n]*', '', actual.decode(), flags=re.S).split())

    def check(contract, member, *clauses):
        path = f'solidity/contracts/{contract}.sol'
        body = re.split(r'\bfunction ', source(path).split(f'function {member}(', 1)[1], maxsplit=1)[0]
        for clause in clauses:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'{contract}.{member} missing ordered clause: {clause}')

    root = 'statoblast/SecurityPool'
    services = 'statoblast/SecurityPoolServices'
    ledger = 'statoblast/QuestionLedger'
    # Main inlined the ledger delegate into QuestionLedger.
    delegate = ledger
    engine = 'statoblast/SecurityPoolSettlement'
    book = 'statoblast/SecurityPoolSettlementBook'
    token = 'statoblast/tokens/ShareToken'
    erc1155 = 'statoblast/tokens/ERC1155'

    check(root, 'createCompleteSet',
          'services.purchase(msg.sender, universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee);')
    # The cash goes to settlement custody and the purchase fee to capital, both from the trader.
    check(services, 'purchase',
          'IQuestionLedger pool = securityPool().prepareServicePurchase(universeId, questionId);',
          'Collateral.pull(collateral, trader, address(securityPool().settlement()), cash);',
          'Collateral.pull(collateral, trader, address(capital), fee);',
          'currentPurchase = Purchase(address(pool), cash, fee);',
          'minted = pool.createCompleteSet(cash, recipient, minimumShares);')
    check(ledger, 'createCompleteSet',
          "require(msg.sender == address(services), 'Use security pool purchase');",
          '(completeSetsToMintAttoShares, shareTokenSupplyAttoShares, settlementCollateralAttoEth) = services.mintQuestionSettlement(cash);',
          'services.completePurchaseFunding();',
          'shareToken().mintCompleteSets(universeId(), recipient, completeSetsToMintAttoShares);')
    check(services, 'mintQuestionSettlement',
          'cash == active.cash', 'currentPurchase.cash = 0;',
          'settlement.mint(msg.sender, cash, _clock().securityPoolTime(universeId));',
          'return (minted, snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth);')
    check(engine, 'mint', 'shares = ledger.mint(bookId, source.questionId, cash, timestamp);',
          '_collectFees(source.universeId, bookId)')
    check(book, 'mint', 'require(cashAttoEth > 0,', '_quoteMint(bookId, questionId, cashAttoEth);',
          'require(outcomeShares > 0,', 'state.units += creditedUnits;',
          'state.outcomeSupplyAttoShares += outcomeShares;', 'book.cashAttoEth += cashAttoEth;',
          'book.units += creditedUnits;', '_carryDust(bookId, book, dust);')

    check(ledger, 'redeemCompleteSet',
          'shareToken().burnCompleteSets(universeId(), msg.sender, amountAttoShares);',
          '_redeemSecurityPoolSettlement(msg.sender, amountAttoShares);')
    check(ledger, '_redeemSecurityPoolSettlement',
          'if (burnedShares == 0) return 0;', 'securityPool().services().redeemQuestionSettlement(recipient, burnedShares);')
    check(services, 'redeemQuestionSettlement',
          'settlement.redeem(msg.sender, recipient, shares, _clock().securityPoolTime(universeId));')
    check(engine, 'redeem', '(cashAttoEth, ) = ledger.redeem(bookId, source.questionId, shares, timestamp);',
          '_collectFees(source.universeId, bookId)', 'Collateral.send(collateralToken(), recipient, cashAttoEth);')
    check(book, 'redeem', 'SettlementMath.unitsForRedeemedShares(',
          'if (frozenBookId == 0)', 'cashAttoEth = _releaseUnits(bookId, book, unitsBurned, true);',
          'state.units -= unitsBurned;', 'state.outcomeSupplyAttoShares -= outcomeShares;')
    check(book, 'collectFees', 'book.feeCashAttoEth -= cashAttoEth;')
    # Collected fees leave the book's escrow and are owed to capital, outside the actor's value.
    check(engine, '_collectFees', 'ledger.collectFees(bookId, feesAttoEth);',
          'universes[universeId].owedCapitalFeesAttoEth += feesAttoEth;')

    if 'uint256 constant NUM_OUTCOMES = 3;' not in source('solidity/contracts/Constants.sol'):
        raise SystemExit('Unexpected complete-set width')
    check(token, '_completeSet', 'i < Constants.NUM_OUTCOMES',
          '_tokenIds[i] = TokenId.getTokenId(_universeId, BinaryOutcomes.BinaryOutcome(i));',
          '_values[i] = amountAttoShares;')
    check('statoblast/tokens/TokenId', 'getTokenId', '(uint256(_universeId) << 8) | uint8(_outcome)')
    check(token, 'mintCompleteSets', '_completeSet(_universeId, amountAttoShares);',
          '_mintBatch(_account, _tokenIds, _values);')
    check(token, 'burnCompleteSets', '_completeSet(_universeId, amountAttoShares);',
          '_burnBatch(_owner, _tokenIds, _values);')
    check(token, '_burnBatch', '_requireUnseparatedBurn(account, ids[i], values[i]);',
          'super._burnBatch(account, ids, values);')
    check(erc1155, 'balanceOf', 'return _balances[id][account];')
    check(erc1155, '_mintBatch', 'i < ids.length',
          '_balances[ids[i]][to] = values[i] + _balances[ids[i]][to];')
    check(erc1155, '_burnBatch', 'i < ids.length',
          '_balances[ids[i]][account] = _balances[ids[i]][account] - values[i];')
    check('Collateral', 'pull', 'token.safeTransferFrom(from, to, amount);',
          'token.balanceOf(to) == beforeBalance + amount',
          'token.balanceOf(from) + amount == beforeSender')
    check('Collateral', 'send', 'if (amount == 0) return;',
          'token.safeTransfer(to, amount);', 'token.balanceOf(to) == beforeBalance + amount',
          'token.balanceOf(address(this)) + amount == beforeSender')

    here = Path(__file__).resolve().parent
    runpy.run_path(str(here.parent / 'PublicQuote' / 'bind-source.py'))['main'](repo)
    runpy.run_path(str(here.parent / 'Reservation' / 'bind-source.py'))['main'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
