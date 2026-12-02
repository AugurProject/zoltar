"""Pin and check the purchase, reporting, and complete-set exit projections."""

import re
import runpy
import subprocess
import sys
from pathlib import Path


def main(repo, compiler):
    here = Path(__file__).resolve().parent
    inv66 = runpy.run_path(str(here.parents[1] / 'inv66' / 'bind-source.py'))
    baseline = inv66['BASELINE']

    def contract(name):
        path = f'solidity/contracts/statoblast/{name}.sol'
        source = (repo / path).read_bytes()
        expected = subprocess.check_output(['git', 'show', f'{baseline}:{path}'], cwd=repo)
        if source != expected:
            raise SystemExit(f'{path} differs from {baseline}')
        return re.sub(r'/\*.*?\*/|//[^\n]*', '', source.decode(), flags=re.S)

    def check(name, member, *clauses, no_schedule=False):
        source = contract(name)
        entry = re.search(rf'\b(?:function|modifier) {member}\([^{{;]*{{', source)
        if entry is None:
            raise SystemExit(f'{name}.{member} missing')
        signature, _, tail = source[entry.start():].partition('{')
        depth = 1
        for index, char in enumerate(tail):
            depth += (char == '{') - (char == '}')
            if depth == 0:
                break
        else:
            raise SystemExit(f'{name}.{member} missing closing brace')
        body = ' '.join((signature + '{' + tail[:index]).split())
        if no_schedule and re.search(r'\b(?:scheduleFinality|onQuestionFinalityChanged|depositWalletRep)\s*\(|\.finalAfter\s*=(?!=)', body):
            raise SystemExit(f'{name}.{member} unexpectedly updates finality')
        for clause in clauses:
            _, found, body = body.partition(clause)
            if not found:
                raise SystemExit(f'{name}.{member} missing ordered clause: {clause}')

    root = 'SecurityPool'
    coordinator = 'SecurityPoolForkCoordinator'
    services = 'SecurityPoolServices'
    engine = 'SecurityPoolSettlement'
    book = 'SecurityPoolSettlementBook'
    pricing = 'SecurityPoolSettlementPricing'
    state = 'SecurityPoolSettlementState'
    ledger = 'QuestionLedger'
    delegate = 'QuestionLedgerDelegate'

    check(root, 'createCompleteSet', 'services.purchase(', no_schedule=True)
    check(root, 'prepareServicePurchase', '_requireAdmitted(questionId);', no_schedule=True)
    check(services, 'purchase', 'currentPurchase = Purchase(address(pool), cash);',
          'minted = pool.createCompleteSet(cash, recipient, minimumShares, fee);', no_schedule=True)
    check(ledger, 'createCompleteSet', 'external isOperational',
          'abi.encodeCall(QuestionLedgerDelegate.createCompleteSet,',
          'refreshSecurityPoolFees();', 'shareToken.mintCompleteSets(', no_schedule=True)
    check(delegate, 'createCompleteSet',
          "require(address(escalationGame) == address(0), 'Escalation mint closed');",
          "require(block.timestamp < questionData.getQuestionEndDate(questionId), 'Question ended');",
          '.mintQuestionSettlement(cash);', no_schedule=True)
    check(root, 'mintQuestionSettlement', 'services.mintQuestionSettlement(pool, cash);', no_schedule=True)
    check(services, 'mintQuestionSettlement', 'root.settlement().mint(address(pool), cash, root.securityPoolTime(universeId));',
          no_schedule=True)
    check(engine, 'mint', 'ledger.mint(bookId, source.questionId, cash, timestamp);', no_schedule=True)
    check(book, 'mint', '_accrueFees(bookId, book, securityPoolTimestamp);',
          '_quoteMint(bookId, questionId, cashAttoEth);', '_storeQuestion(bookId, questionId, state, 0);',
          no_schedule=True)
    check(pricing, '_quoteMint', '_activeBook(bookId);', 'require(isCashFunded(bookId)',
          'require(frozenBookId == 0 && state.finalAfter == 0,', no_schedule=True)

    check(ledger, 'depositWalletRepToEscalationGame', 'QuestionLedgerDelegate.depositWalletRep')
    check(delegate, 'depositWalletRep', 'if (address(escalationGame) == address(0))',
          'require(block.timestamp >= context.questionData.getQuestionEndDate(context.questionId),',
          'escalationGame = context.escalationGameFactory.deployEscalationGame(',
          'escalationGame.recordDepositFromQuestionLedger(')
    check('EscalationGame', 'recordDepositFromQuestionLedger', 'EscalationGameDepositDelegate.recordDeposit')
    check('EscalationGameDepositDelegate', 'recordDeposit', '_recordDeposit(')
    check('EscalationGameDepositDelegate', '_recordDeposit',
          'normalizeFinalAfter(_reporterFinalAfter())', '.onQuestionFinalityChanged(finalAfter);')
    check('EscalationGameDepositDelegate', '_reporterFinalAfter', '_strictStakeLeader()',
          '.getEscalationGameEndDate();')
    check('EscalationGameRepCustody', 'normalizeFinalAfter',
          'finalAfter != 0 && finalAfter < block.timestamp ? CheckedCast.toUint48(block.timestamp) : finalAfter;')
    check(root, 'securityPoolTime', '.securityPoolTime(universeId);')
    check(root, 'securityPoolTimeForNative', '.securityPoolTimeForNative(universeId, timestamp);')
    check(coordinator, 'securityPoolTime', '_securityPoolTimeAt(universeId, wall == 0 ? block.timestamp')
    check(coordinator, 'securityPoolTimeForNative', 'return _securityPoolTimeAt(universeId, timestamp);')
    check(coordinator, '_securityPoolTimeAt', 'clock.securityPoolTimeAnchor +',
          'wall - clock.wallAnchor', 'securityPoolTimestamp <= type(uint48).max')
    check(root, 'onQuestionFinalityChanged',
          'require(address(pool.escalationGame()) == msg.sender,',
          'services.onQuestionFinalityChanged(pool, nativeFinalAfter);')
    check(services, 'onQuestionFinalityChanged', 'root.securityPoolTimeForNative(universeId, nativeFinalAfter)',
          'root.settlement().scheduleFinality(address(pool), finalAfter, root.securityPoolTime(universeId), root.annualFeeBps() * root.resolutionFeePeriod());')
    check(engine, 'scheduleFinality', 'Math.mulDiv(state.feePrincipalAttoEth, resolutionFeeNumerator,',
          'ledger.scheduleFinality(bookId, source.questionId, finalAfter, timestamp, units);')
    check(book, '_liveQuestion', '_activeBook(bookId);', '_accrueFees(bookId, book, securityPoolTimestamp);',
          "require(frozenBookId == 0, 'Final claim fees closed');", no_schedule=True)
    check(book, 'scheduleFinality', '_liveQuestion(bookId, questionId, securityPoolTimestamp);',
          '_replaceFeeStream(bookId, book, questionId, state, 0, 0);',
          'require(!_isMature(book, state.finalAfter, book.securityPoolTimestamp),',
          'require(finalAfter == 0 || finalAfter >= securityPoolTimestamp,',
          'state.finalAfter = finalAfter;', 'if (resolutionFeeUnits != 0 && !state.resolutionFeeCharged)',
          '_storeQuestion(bookId, questionId, state, 0);')

    check(ledger, 'isOperational', '_requireUnforkedOperational(zoltar.getForkTime(universeId));')
    check('QuestionLedgerStorage', '_requireUnforkedOperational',
          "require(forkTime == 0, 'Forked');", "require(systemState == SystemState.Operational, 'Pool inactive');")
    check(ledger, 'redeemCompleteSet', 'external isOperational', 'updateSettlementCollateral();',
          'abi.encodeCall(QuestionLedgerDelegate.redeemCompleteSet,', 'refreshSecurityPoolFees();', no_schedule=True)
    check(ledger, 'updateSettlementCollateral', 'QuestionLedgerDelegate.accrueSettlementCollateral', no_schedule=True)
    check(ledger, 'refreshSecurityPoolFees', 'QuestionLedgerDelegate.refreshSettlement', no_schedule=True)
    check(delegate, 'accrueSettlementCollateral', '_synchronizeSettlement(false);', no_schedule=True)
    check(delegate, 'refreshSettlement', '_synchronizeSettlement(true);', no_schedule=True)
    check(delegate, '_synchronizeSettlement', 'settlement.refreshQuestionSettlement()',
          'settlement.checkpointQuestionSettlement();', no_schedule=True)
    check(root, 'checkpointQuestionSettlement', 'services.checkpointQuestionSettlement(_pool(msg.sender), false);',
          no_schedule=True)
    check(root, 'refreshQuestionSettlement', 'services.checkpointQuestionSettlement(_pool(msg.sender), true);',
          no_schedule=True)
    check(services, 'checkpointQuestionSettlement',
          'if (!refresh || capital.zoltar().getForkTime(universeId) != 0 || settlement.isQuestionScheduled(address(pool)))',
          'settlement.checkpointQuestion(address(pool), timestamp);',
          'settlement.replaceFeeStream(address(pool), rate, end, timestamp);', no_schedule=True)
    check(engine, 'isQuestionScheduled', 'state.finalAfter != 0', no_schedule=True)
    check(engine, 'replaceFeeStream', 'ledger.replaceFeeStream(bookId, source.questionId, rateAttoEthPerSecond, end, timestamp);',
          no_schedule=True)
    check(book, 'replaceFeeStream', '_replaceFeeStream(', '_storeQuestion(bookId, questionId, state, 0);',
          no_schedule=True)
    check(book, '_replaceFeeStream', 'state.feeRateAttoEthPerSecond = rateAttoEthPerSecond;', no_schedule=True)
    check(engine, 'checkpointQuestion', 'ledger.finalizeQuestion(bookId, source.questionId, timestamp);', no_schedule=True)
    check(book, 'finalizeQuestion', 'if (book.isSealed) return;',
          '_accrueFees(bookId, book, securityPoolTimestamp);',
          'if (frozenBookId == 0) _finalizeQuestion(bookId, book, questionId, state);', no_schedule=True)
    check(book, 'checkpointFees',
          'if (!book.isSealed) _accrueFees(bookId, book, securityPoolTimestamp);', no_schedule=True)
    check(book, '_accrueFees', 'securityPoolTimestamp >= book.securityPoolTimestamp && securityPoolTimestamp <= block.timestamp',
          'book.securityPoolTimestamp = securityPoolTimestamp;', '_chargeFees(', no_schedule=True)
    check(book, '_isMature', 'return deadline != 0 && deadline < securityPoolTimestamp && book.minimumFinalAfter < securityPoolTimestamp;')
    check(book, '_finalizeQuestion',
          'if (!_isMature(book, state.finalAfter, book.securityPoolTimestamp) || state.units == 0) return 0;',
          '_reserveClaim(bookId, book, state.units, true);',
          '_storeQuestion(bookId, questionId, state, frozenBookId);', no_schedule=True)
    check(book, '_reserveClaim', '_releaseUnits(bookId, book, units, carryDust);',
          'FrozenBook(cashAttoEth, units, bookId);', no_schedule=True)
    check(book, '_releaseUnits', 'if (units == book.units) cashAttoEth = book.cashAttoEth;',
          'cashAttoEth = value / UNIT_SCALE;',
          'if (carryDust && isCashFunded(bookId)) _carryDust(bookId, book, value % UNIT_SCALE);',
          'book.cashAttoEth -= cashAttoEth;', 'book.units -= units;', '_clearEmptyBook(bookId, book);',
          no_schedule=True)
    check(book, 'scaledQuestion', 'state = _materializeFees(book, stored.question);',
          'frozenBookId = _frozenBookId(book, stored);', no_schedule=True)
    check(book, '_materializeFees', 'if (state.feeRateAttoEthPerSecond == 0) return state;', no_schedule=True)
    check(book, '_storeQuestion', 'SecurityPoolSettlementWriter.writeQuestion', no_schedule=True)
    check(state, '_frozenBookId', 'if (frozenBookId != 0 || stored.question.finalAfter == 0) return frozenBookId;',
          'frozenHistory.ceiling(book.frozenRoot, stored.question.finalAfter)')
    check(state, 'writeQuestion', 'question: state, frozenBookId: frozenBookId == 0 ? stored.frozenBookId : frozenBookId',
          no_schedule=True)

    check(delegate, 'redeemCompleteSet', 'shareToken.burnCompleteSets(universeId, redeemer, amountAttoShares);',
          '_redeemSecurityPoolSettlement(redeemer, amountAttoShares);', no_schedule=True)
    check('tokens/ShareToken', 'burnCompleteSets', '_completeSet(_universeId, amountAttoShares);',
          '_burnBatch(_owner, _tokenIds, _values);', no_schedule=True)
    check(delegate, '_redeemSecurityPoolSettlement', '.redeemQuestionSettlement(recipient, burnedShares);', no_schedule=True)
    check(root, 'redeemQuestionSettlement', 'services.redeemQuestionSettlement(_pool(msg.sender), recipient, burnedShares);',
          no_schedule=True)
    check(services, 'redeemQuestionSettlement', 'root.settlement().redeem(address(pool), recipient, shares, root.securityPoolTime(universeId));',
          no_schedule=True)
    check(engine, 'redeem', 'ledger.redeem(bookId, source.questionId, shares, timestamp);',
          'Collateral.send(collateralToken, recipient, cashAttoEth);', no_schedule=True)
    check(book, 'redeem', 'if (!book.isSealed && frozenBookId == 0) frozenBookId = _finalizeQuestion(',
          'SettlementMath.unitsForRedeemedShares(', '_releaseUnits(bookId, book, unitsBurned, true);',
          'require(frozen.sourceBookId == bookId,', 'SettlementMath.cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned);',
          'frozen.cashAttoEth -= cashAttoEth;', 'frozen.units -= unitsBurned;',
          'state.outcomeSupplyAttoShares -= outcomeShares;', '_storeQuestion(bookId, questionId, state, 0);',
          no_schedule=True)
    check(book, '_quoteRedemption',
          'SettlementMath.cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned)')
    check('SecurityPoolSettlementMath', 'cashForUnits', 'if (burned == 0) return 0;',
          'return burned == units ? cash : rawValue(burned, netCash(cash, remainder), units, Math.Rounding.Floor);')

    # INV-67 binds the mature quote and INV-66 checks the typed arithmetic closure.
    runpy.run_path(str(here.parent / 'bind-source.py'))['main'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
