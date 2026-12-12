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
    # Main inlined the ledger delegate into QuestionLedger, and Services now authenticates
    # question callbacks itself (_registeredLedger) instead of routing through the root.
    delegate = ledger

    check(root, 'createCompleteSet', 'services.purchase(', no_schedule=True)
    check(root, 'prepareServicePurchase', '_requireAdmitted(questionId);', no_schedule=True)
    check(services, 'purchase', 'securityPool().prepareServicePurchase(universeId, questionId);',
          'currentPurchase = Purchase(address(pool), cash, fee);',
          'minted = pool.createCompleteSet(cash, recipient, minimumShares);', no_schedule=True)
    check(ledger, 'createCompleteSet', 'external isOperational',
          "require(msg.sender == address(services), 'Use security pool purchase');",
          "require(address(escalationGame) == address(0), 'Escalation mint closed');",
          "require(block.timestamp < questionData.getQuestionEndDate(questionId()), 'Question ended');",
          'services.mintQuestionSettlement(cash);', '_synchronizeSettlement(true);',
          'shareToken().mintCompleteSets(', no_schedule=True)
    check(services, '_registeredLedger', 'settlement.questions(msg.sender);',
          "require(registered, 'Unknown question callback');", no_schedule=True)
    check(services, 'mintQuestionSettlement', '_registeredLedger();',
          "require(msg.sender == active.pool && cash != 0 && cash == active.cash,",
          'settlement.mint(msg.sender, cash, _clock().securityPoolTime(universeId));', no_schedule=True)
    check(engine, 'mint', 'ledger.mint(bookId, source.questionId, cash, timestamp);', no_schedule=True)
    check(book, 'mint', '_accrueFees(bookId, book, securityPoolTimestamp);',
          '_quoteMint(bookId, questionId, cashAttoEth);', '_storeQuestion(bookId, questionId, state, 0);',
          no_schedule=True)
    check(pricing, '_quoteMint', '_activeBook(bookId);', 'require(isCashFunded(bookId)',
          'require(frozenBookId == 0 && state.finalAfter == 0,', no_schedule=True)

    check(ledger, 'depositWalletRepToEscalationGame', 'if (address(game) == address(0))',
          'require(block.timestamp >= questionData.getQuestionEndDate(questionId()),',
          'game = escalationGameFactory.deployEscalationGame(',
          'game.recordDepositFromQuestionLedger(')
    check('EscalationGame', 'recordDepositFromQuestionLedger', 'EscalationGameDepositDelegate.recordDeposit')
    check('EscalationGameDepositDelegate', 'recordDeposit',
          'normalizeFinalAfter(_reporterFinalAfter())', '.onQuestionFinalityChanged(finalAfter);')
    check('EscalationGameDepositDelegate', '_reporterFinalAfter', '_strictStakeLeader()',
          '.getEscalationGameEndDate();')
    check('EscalationGameRepCustody', 'normalizeFinalAfter',
          'finalAfter != 0 && finalAfter < block.timestamp ? CheckedCast.toUint48(block.timestamp) : finalAfter;')
    # Services reads the coordinator's clock directly (its _clock() is the pool's forkController).
    check(services, '_clock', 'return securityPool().forkController();')
    check(coordinator, 'securityPoolTime', '_forkAwareTimeAt(universeId, wall == 0 ? block.timestamp')
    check(coordinator, '_forkAwareTimeAt', 'return _securityPoolTimeAt(universeId, wall);')
    check(coordinator, 'securityPoolTimeForNative', 'return _securityPoolTimeAt(universeId, timestamp);')
    check(coordinator, '_securityPoolTimeAt', 'clock.securityPoolTimeAnchor +',
          'wall - wallAnchor', 'securityPoolTimestamp <= type(uint48).max')
    check(root, 'onQuestionFinalityChanged',
          'require(address(pool.escalationGame()) == msg.sender,',
          'services.onQuestionFinalityChanged(pool, nativeFinalAfter);')
    check(services, 'onQuestionFinalityChanged', 'clock.securityPoolTimeForNative(universeId, nativeFinalAfter)',
          'securityPool().settlement().scheduleFinality(address(pool), finalAfter, clock.securityPoolTime(universeId), securityPool().annualFeeBps() * securityPool().resolutionFeePeriod());')
    check(engine, 'scheduleFinality', 'Math.mulDiv(state.feePrincipalAttoEth, resolutionFeeNumerator,',
          'ledger.scheduleFinality(bookId, source.questionId, finalAfter, timestamp, units);')
    check(book, '_liveQuestion', '_activeBook(bookId);', '_accrueFees(bookId, book, securityPoolTimestamp);',
          "require(frozenBookId == 0, 'Final claim fees closed');", no_schedule=True)
    check(book, 'scheduleFinality', '_liveQuestion(bookId, questionId, securityPoolTimestamp);',
          '_replaceFeeStream(bookId, book, questionId, state, 0, 0);',
          'require(!_isMature(book, state.finalAfter, book.securityPoolTimestamp),',
          'require(finalAfter == 0 || finalAfter >= securityPoolTimestamp,',
          'state.finalAfter = finalAfter;', 'if (resolutionFeeUnits != 0 && !state.resolutionFeeCharged && isCashFunded(bookId))',
          '_storeQuestion(bookId, questionId, state, 0);')

    check(ledger, 'isOperational', '_requireUnforkedOperational(zoltar.getForkTime(universeId()));')
    check(ledger, '_requireUnforkedOperational', "require(forkTime == 0, 'Forked');", '_requireOperational();')
    check(ledger, '_requireOperational', "require(systemState == SystemState.Operational, 'Pool inactive');")
    check(ledger, 'redeemCompleteSet', 'external isOperational', 'updateSettlementCollateral();',
          'shareToken().burnCompleteSets(universeId(), msg.sender, amountAttoShares);',
          '_redeemSecurityPoolSettlement(msg.sender, amountAttoShares);', '_synchronizeSettlement(true);',
          no_schedule=True)
    check(ledger, 'updateSettlementCollateral', '_synchronizeSettlement(false);', no_schedule=True)
    check(ledger, 'refreshSecurityPoolFees', '_synchronizeSettlement(true);', no_schedule=True)
    check(ledger, '_synchronizeSettlement', 'securityPool().services().checkpointQuestionSettlement(refresh);',
          no_schedule=True)
    check(services, 'checkpointQuestionSettlement', '_registeredLedger();',
          'if (!refresh || capital.zoltar().getForkTime(universeId) != 0 || settlement.isQuestionScheduled(msg.sender))',
          'settlement.checkpointQuestion(msg.sender, timestamp);',
          'settlement.replaceFeeStream(msg.sender, rate, end, timestamp);', no_schedule=True)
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

    check('tokens/ShareToken', 'burnCompleteSets', '_completeSet(_universeId, amountAttoShares);',
          '_burnBatch(_owner, _tokenIds, _values);', no_schedule=True)
    check(delegate, '_redeemSecurityPoolSettlement', 'if (burnedShares == 0) return 0;',
          '.redeemQuestionSettlement(recipient, burnedShares);', no_schedule=True)
    check(services, 'redeemQuestionSettlement', '_registeredLedger();',
          'settlement.redeem(msg.sender, recipient, shares, _clock().securityPoolTime(universeId));',
          no_schedule=True)
    check(engine, 'redeem', 'ledger.redeem(bookId, source.questionId, shares, timestamp);',
          'Collateral.send(collateralToken(), recipient, cashAttoEth);', no_schedule=True)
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
