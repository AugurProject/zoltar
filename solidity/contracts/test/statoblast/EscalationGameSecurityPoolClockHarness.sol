// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolReporterLedgerBindings } from '../../statoblast/libraries/bindings/SecurityPoolReporterLedgerBindings.sol';

import { Zoltar } from '../../Zoltar.sol';
import { EscalationGameProofTestQuestionLedger } from './EscalationGameProofTestQuestionLedger.sol';
import { SecurityPoolReporterLedger } from '../../statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol';
import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';

/// @dev Real game/report custody with a branch clock: it reads `inheritedTime` until the branch activates at
/// `activatedAt`, then `inheritedTime + 1` onward, like the fork coordinator's child clock.
contract EscalationGameSecurityPoolClockHarness is EscalationGameProofTestQuestionLedger {
	uint48 public immutable activatedAt;
	uint48 public immutable inheritedTime;
	SecurityPoolReporterLedger public immutable reporterLedger;

	constructor(Zoltar protocol, uint48 activation, uint48 inherited) EscalationGameProofTestQuestionLedger(protocol, 0) {
		activatedAt = activation;
		inheritedTime = inherited;
		reporterLedger = SecurityPoolReporterLedger(SecurityPoolBoundClones.create(address(new SecurityPoolReporterLedger()), SecurityPoolReporterLedgerBindings.encode(SecurityPoolReporterLedgerBindings.Config({securityPool: address(this), zoltar: address(protocol)}))));
		reporterLedger.initialize(0);
	}

	function questionId() public pure override returns (uint256) {
		return 17;
	}
	function reporters() external view override returns (address) {
		return address(reporterLedger);
	}
	function securityPoolTime(uint248) public view override returns (uint48) {
		return
			block.timestamp < activatedAt ? inheritedTime : uint48(inheritedTime + 1 + block.timestamp - activatedAt);
	}
	function nativeTimeForSecurityPoolTime(uint248, uint48 timestamp) external view override returns (uint48) {
		return timestamp <= inheritedTime ? activatedAt - 1 : activatedAt - 1 + timestamp - inheritedTime;
	}
	function forkSecurityPoolTime(uint248) external view returns (uint48) {
		return securityPoolTime(0);
	}
	function fixedQuestionFinalAfter(uint248, uint256) external view override returns (uint48) {
		return inheritedTime;
	}
	function registerReporterGame(address game) external override {
		require(game == address(escalationGame), 'Wrong test game');
		reporterLedger.registerGame(universeId, questionId(), game);
	}
	/// @dev Real reporter custody credits a game only through its own deposits, and these
	/// clock scenarios inherit no carried principal that would need funding.
	function fundReporterBalance(uint256) public pure override {}
}
