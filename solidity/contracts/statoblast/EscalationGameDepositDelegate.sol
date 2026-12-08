// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameStorage } from './EscalationGameStorage.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPoolReporterHost, ISecurityPoolReporterLedger } from './interfaces/ISecurityPoolReporterLedger.sol';
import { IQuestionLedger, SystemState } from './interfaces/IQuestionLedger.sol';
import { IEscalationGameAuthorization, IEscalationGameEvents } from './interfaces/IEscalationGame.sol';
import {
	IEscalationGameCarrySource,
	IEscalationGameDepositContext
} from './interfaces/IEscalationGameDelegateContexts.sol';
import { IERC20PermitAuthorization, IERC3009Authorization } from '../vendor/authorization/IERC20Authorization.sol';
import {
	Deposit,
	MAX_DEPOSITS_PER_OUTCOME,
	NonDecisionState,
	OutcomeState,
	depositIdOf
} from './EscalationGameTypes.sol';

contract EscalationGameDepositDelegate is EscalationGameStorage, IEscalationGameEvents, IEscalationGameAuthorization {
	using SafeERC20Ops for IERC20;

	function settleOrdinaryGame(bool releaseSurplus) external returns (uint256) {
		require(!forkContinuation && nonDecisionState == NonDecisionState.None, 'Not ordinary settlement');
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		ISecurityPoolReporterLedger custody;
		if (!ordinarySettlementInitialized) {
			BinaryOutcomes.BinaryOutcome outcome = game.getFinalQuestionResolution();
			require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
			uint256 winningPrincipal = outcomeState[uint8(outcome)].balanceAttoRep;
			(uint256 payout, uint256 burn) = EscalationGameMath.computeOrdinaryWinningWithdrawal(winningPrincipal, winningPrincipal, game.getBindingCapitalAttoRep(), winningPrincipal);
			ordinaryWinningReserveAttoRep = payout + burn;
			custody = EscalationGameRepCustody.ledger(questionLedger);
			require(EscalationGameRepCustody.balance(custody) >= ordinaryWinningReserveAttoRep, 'Winner reserve underfunded');
			ordinarySettlementOutcome = outcome;
			ordinarySettlementInitialized = true;
			totalDisputeStakedAttoRep = winningPrincipal;
			emit OrdinarySettlementInitialized(outcome, winningPrincipal, ordinaryWinningReserveAttoRep);
		}
		if (!releaseSurplus) return 0;
		if (address(custody) == address(0)) custody = EscalationGameRepCustody.ledger(questionLedger);
		uint256 amount = EscalationGameRepCustody.balance(custody) - ordinaryWinningReserveAttoRep;
		if (amount == 0) return 0;
		EscalationGameRepCustody.transfer(custody, questionLedger, amount);
		IQuestionLedger(questionLedger).burnEscalationWinnerHaircut(amount);
		emit OrdinaryResidualRepBurned(amount);
		return amount;
	}

	/// @notice Question-ledger-only delegate target: copies the per-outcome carried principal and resolution balances of
	/// `source`, the game this fork continuation continues.
	/// @dev The source's universe has forked, so its deposits, and those of every game it continues, are
	/// complete; claims read them from those games. The forker names `source` from the security pool reporter ledger.
	function initializeForkCarry(address source) external {
		require(msg.sender == IEscalationGameDepositContext(address(this)).questionLedger(), 'Only question ledger');
		require(forkContinuation, 'No fork mode');
		require(sourceGame == address(0), 'Carry initialized');
		require(source != address(0) && source != address(this), 'Bad source game');
		sourceGame = source;
		uint256[3] memory carryTotalsAttoRep = IEscalationGameCarrySource(source).getCarryTotalsAttoRep();
		uint256[3] memory resolutionBalancesAttoRep = IEscalationGameCarrySource(source).getOutcomeBalancesAttoRep();
		uint256 totalCarryAttoRep;
		for (uint8 index = 0; index < 3; index++) {
			OutcomeState storage state = outcomeState[index];
			state.balanceAttoRep = resolutionBalancesAttoRep[index];
			state.inheritedUnresolvedTotalAttoRep = carryTotalsAttoRep[index];
			totalCarryAttoRep += carryTotalsAttoRep[index];
		}
		// No deposit can precede the installed carry, so inherited backing is the whole escrow.
		forkCarryDisputeStakedAttoRep = forkCarryInitialBackingAttoRep;
		totalDisputeStakedAttoRep = forkCarryInitialBackingAttoRep;
		forkCarryRequiresBacking = totalCarryAttoRep > 0;
		// The refreshed cache is the inherited median; two balances reach the threshold exactly when it does.
		_refreshCurveCrossing();
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.InheritedThresholdTie;
			emit InheritedThresholdTie(source);
		}
	}

	/// @notice Game delegatecall target: records a pool-funded deposit for `depositor` on `outcome` and returns its deposit id.
	function recordDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) external returns (uint256 depositId) {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		return
			_recordDeposit(questionLedger, game.repToken(), depositor, outcome, amountAttoRep, expectedCumulativeRepAmountAttoRep);
	}

	/// @notice Game delegatecall target: transfers the caller's previewed REP deposit on `outcome` into the game and records it.
	function depositRepOnOutcome(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep) external {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		(address questionLedger, ) = _validateGameForDeposit(game);
		(uint256 depositedAttoRep, uint256 resultingCumulativeAttoRep) = game.previewDepositOnOutcome(outcome, maximumDepositAttoRep);
		address token = game.repToken();
		IERC20(token).safeTransferFrom(msg.sender, address(this), depositedAttoRep);
		_recordDeposit(questionLedger, token, msg.sender, outcome, depositedAttoRep, resultingCumulativeAttoRep);
	}

	/// @notice Game delegatecall target: like `depositRepOnOutcome`, after a permit, falling back to an existing allowance.
	function depositRepOnOutcomeWithPermit(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		(address questionLedger, uint248 universeId) = _validateGameForDeposit(game);
		require(universeId != 0, 'Genesis REP does not support permit');
		(uint256 depositedAttoRep, uint256 resultingCumulativeAttoRep) = game.previewDepositOnOutcome(outcome, maximumDepositAttoRep);
		address token = game.repToken();
		try
			IERC20PermitAuthorization(token).permit(msg.sender, address(this), depositedAttoRep, deadline, v, r, s)
		{} catch {
			require(IERC20(token).allowance(msg.sender, address(this)) >= depositedAttoRep, 'Game permit and allowance insufficient');
		}
		IERC20(token).safeTransferFrom(msg.sender, address(this), depositedAttoRep);
		_recordDeposit(questionLedger, token, msg.sender, outcome, depositedAttoRep, resultingCumulativeAttoRep);
	}

	/// @notice Game delegatecall target: pulls `owner`'s previewed deposit through an ERC-3009 authorization bound to this operation and records it.
	function depositRepOnOutcomeWithAuthorization(address owner, BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		(address questionLedger, uint248 universeId) = _validateGameForDeposit(game);
		(uint256 depositedAttoRep, uint256 resultingCumulativeAttoRep) = game.previewDepositOnOutcome(outcome, maximumDepositAttoRep);
		require(universeId != 0, 'Genesis REP does not support authorization');
		bytes32 operationHash = keccak256(abi.encode(this.depositRepOnOutcomeWithAuthorization.selector, owner, questionLedger, universeId, IQuestionLedger(questionLedger).questionId(), outcome, maximumDepositAttoRep, depositedAttoRep));
		address token = game.repToken();
		IERC3009Authorization(token).receiveWithAuthorization(owner, address(this), depositedAttoRep, validAfter, validBefore, keccak256(abi.encode(nonce, operationHash, owner)), v, r, s);
		_recordDeposit(questionLedger, token, owner, outcome, depositedAttoRep, resultingCumulativeAttoRep);
	}

	/// @dev Returns the game's own question ledger and universe, read through the game so a direct delegate call fails here.
	function _validateGameForDeposit(IEscalationGameDepositContext game) private view returns (address questionLedger, uint248 universeId) {
		questionLedger = game.questionLedger();
		require(!forkContinuation || (forkResumedAt != 0 && fixedQuestionOutcome == BinaryOutcomes.BinaryOutcome.None), 'Fork game');
		IQuestionLedger pool = IQuestionLedger(questionLedger);
		require(address(pool.escalationGame()) == address(this), 'Game inactive');
		require(pool.systemState() == SystemState.Operational, 'Pool inactive');
		universeId = pool.universeId();
		require(pool.zoltar().getForkTime(universeId) == 0, 'Forked');
	}

	/// @dev `questionLedger` and `token` are the game's immutable question ledger and its REP token.
	function _recordDeposit(address questionLedger, address token, address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) private returns (uint256 depositId) {
		// Every caller previews this exact deposit earlier in the same call, which enforces the open
		// game, its start bond, the room left and the tie trim. Indexing outcomeState panics for None.
		require(outcomeState[uint8(outcome)].balanceAttoRep < nonDecisionThresholdAttoRep, 'Outcome full');
		uint256 minimumBefore = _minimumOutcomeBalance();
		// Continuations register before resuming. Ordinary games register on their first deposit.
		bool firstOrdinaryDeposit = !forkContinuation && _depositCount() == 0;
		depositId = _appendDeposit(depositor, outcome, amountAttoRep, expectedCumulativeRepAmountAttoRep);
		address authority = EscalationGameRepCustody.securityPool(questionLedger);
		uint48 finalAfter = EscalationGameRepCustody.normalizeFinalAfter(_reporterFinalAfter());
		if (firstOrdinaryDeposit) ISecurityPoolReporterHost(authority).registerReporterGame(address(this));
		EscalationGameRepCustody.receiveDeposit(authority, questionLedger, token, amountAttoRep, finalAfter);
		// No token transfer or surplus burn runs until the new principal is credited.
		_accrueOrdinarySurplus(questionLedger, minimumBefore);
		ISecurityPoolReporterHost(authority).onQuestionFinalityChanged(finalAfter);
		IQuestionLedger(questionLedger).refreshSecurityPoolFees();
	}

	function _refreshCurveCrossing() private {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		uint256 binding = game.getBindingCapitalAttoRep();
		if (binding == cachedBindingCapitalAttoRep) return;
		cachedBindingCapitalAttoRep = binding;
		cachedFinalityElapsed = game.computeCurveFinalityElapsed();
	}

	function _appendDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) private returns (uint256 depositId) {
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage selectedOutcomeState = outcomeState[outcomeIndex];
		selectedOutcomeState.balanceAttoRep = expectedCumulativeRepAmountAttoRep;
		_refreshCurveCrossing();
		totalDisputeStakedAttoRep += amountAttoRep;
		localUnresolvedPrincipalByDepositor[depositor][outcomeIndex] += amountAttoRep;

		uint256 depositIndex = selectedOutcomeState.deposits.length;
		require(depositIndex < MAX_DEPOSITS_PER_OUTCOME, 'Deposit index high');
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		selectedOutcomeState.deposits.push(Deposit({depositor: depositor, amountAttoRep: amountAttoRep, cumulativeAmountAttoRep: expectedCumulativeRepAmountAttoRep}));
		selectedOutcomeState.localUnresolvedTotalAttoRep += amountAttoRep;

		emit DepositOnOutcome(depositor, outcome, amountAttoRep, depositIndex, expectedCumulativeRepAmountAttoRep, _escrowedRepOfDepositor(depositor), totalDisputeStakedAttoRep);
		// The cache was refreshed after this balance write, so it is the current median.
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.Local;
			nonDecisionTimestamp = block.timestamp;
			emit NonDecisionReached(nonDecisionTimestamp);
		}
	}

	/// @dev In an ordinary game the minimum outcome balance is lost whichever outcome wins, so it is
	/// burned as it grows (#1824). Ordinary balances only rise, each deposit raises one outcome and every
	/// deposit runs this burn, so the minimum before the deposit is exactly what earlier deposits already
	/// burned. Fork continuations skip it: a fork-fixed outcome can win holding the minimum balance, and
	/// the other outcomes' escrow repays the principal the parent game already burned.
	function _accrueOrdinarySurplus(address questionLedger, uint256 minimumBefore) private {
		if (forkContinuation) return;
		uint256 minimumBalance = _minimumOutcomeBalance();
		uint256 amount = minimumBalance - minimumBefore;
		if (amount == 0) return;
		EscalationGameRepCustody.transfer(questionLedger, questionLedger, amount);
		IQuestionLedger(questionLedger).burnEscalationWinnerHaircut(amount);
		emit EscalationSurplusBurned(amount, minimumBalance);
	}

	function _depositCount() private view returns (uint256) {
		return outcomeState[0].deposits.length + outcomeState[1].deposits.length + outcomeState[2].deposits.length;
	}

	function _minimumOutcomeBalance() private view returns (uint256 minimumBalance) {
		minimumBalance = outcomeState[0].balanceAttoRep;
		if (outcomeState[1].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[1].balanceAttoRep;
		if (outcomeState[2].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[2].balanceAttoRep;
	}

	/// @notice Game delegatecall target, question-ledger-only: resumes a paused fork-continuation game once its carry funding is complete.
	function resumeFromFork() external {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		require(msg.sender == questionLedger, 'Only question ledger');
		require(forkContinuation, 'No fork mode');
		require(forkResumedAt == 0, 'Fork resumed');
		// Funding is incomplete until the inherited carry is installed.
		require(game.isForkCarryFundingComplete(), 'Fork carry underfunded');
		uint248 universeId = IQuestionLedger(questionLedger).universeId();
		ISecurityPoolReporterHost securityPool = ISecurityPoolReporterHost(EscalationGameRepCustody.securityPool(questionLedger));
		uint48 securityPoolTimeAnchor = securityPool.securityPoolTimeForNative(universeId, 0);
		forkResumedAt = securityPool.nativeTimeForSecurityPoolTime(universeId, securityPoolTimeAnchor);
		require(block.timestamp >= forkResumedAt, 'Security pool response period has not started');
		if (game.getEscalationGameEndDate() >= block.timestamp)
			EscalationGameRepCustody.scheduleFinality(questionLedger, _reporterFinalAfter());
		IQuestionLedger(questionLedger).refreshSecurityPoolFees();
		emit ForkContinuationResumed(forkResumedAt);
	}

	function _reporterFinalAfter() private view returns (uint48) {
		uint256 finalAfter;
		if (
			fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None ||
			(nonDecisionState == NonDecisionState.None && _strictStakeLeader() != BinaryOutcomes.BinaryOutcome.None)
		) finalAfter = IEscalationGameDepositContext(address(this)).getEscalationGameEndDate();
		require(finalAfter <= type(uint48).max, 'Reporter finality timestamp too high');
		return uint48(finalAfter);
	}
}
