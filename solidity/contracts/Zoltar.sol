// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Pagination } from './Pagination.sol';
import { UniverseIds } from './UniverseIds.sol';
import { Constants } from './Constants.sol';
import { IERC20 } from './IERC20.sol';
import { IExternalGenesisReputationToken } from './IExternalGenesisReputationToken.sol';
import { ReputationToken } from './ReputationToken.sol';
import { SafeERC20Ops } from './SafeERC20Ops.sol';
import { ZoltarQuestionData } from './ZoltarQuestionData.sol';

contract Zoltar {
	using SafeERC20Ops for IERC20;

	struct Universe {
		uint256 forkTime;
		uint256 forkQuestionId;
		uint256 forkingOutcomeIndex;
		ReputationToken reputationToken;
		uint248 parentUniverseId;
	}

	// Universe ID keys each mapping; child outcome indexes follow deployment order.
	mapping(uint248 => Universe) public universes;
	mapping(uint248 => uint256[]) private deployedChildOutcomeIndexes;
	uint256 private frozenGenesisTheoreticalSupply;
	mapping(uint248 => uint256) private childUniverseTheoreticalSupplySnapshotsAttoRep;
	uint256 public childReputationTokenCount;

	struct AddressRepMigration {
		uint256 migrationRepBalanceAttoRep;
		mapping(uint248 => uint256) childMigrationRepAmountsAttoRep; // how much attoREP migrated to each child universe
	}
	mapping(address => mapping(uint248 => AddressRepMigration)) private migrationRepBalances; // userAddress -> fromUniverse

	event UniverseForked(address indexed forker, uint248 indexed universeId, uint256 indexed questionId, uint256 forkTime, uint256 forkThresholdAttoRep, uint256 migrationRepBalanceAttoRep, uint256 universeTheoreticalSupplyAttoRep);
	event DeployChild(address deployer, uint248 indexed universeId, uint256 indexed outcomeIndex, uint248 indexed childUniverseId, ReputationToken childReputationToken, uint256 childUniverseTheoreticalSupplyAttoRep);
	event MigrationRepAdded(address indexed migrator, uint248 indexed universeId, uint256 amountAttoRep, uint256 migrationRepBalanceAttoRep, uint256 universeTheoreticalSupplyAttoRep);
	event MigrationRepSplit(address indexed migrator, uint248 indexed universeId, uint256 outcomeIndex, uint248 indexed childUniverseId, uint256 amountAttoRep, uint256 childMigrationRepAmountAttoRep);
	event UniverseInitialized(uint248 indexed universeId, uint256 forkTime, uint256 forkQuestionId, uint256 forkingOutcomeIndex, ReputationToken reputationToken, uint248 indexed parentUniverseId, uint256 universeTheoreticalSupplyAttoRep);
	event RepBurned(address indexed burner, uint248 indexed universeId, uint256 amountAttoRep, uint256 universeTheoreticalSupplyAttoRep);

	uint256 public immutable forkThresholdDivisor;
	uint256 public immutable forkBurnDivisor;
	IExternalGenesisReputationToken public immutable genesisReputationToken;
	ZoltarQuestionData public immutable zoltarQuestionData;
	uint256 private burnedGenesisAttoRep;

	constructor(ZoltarQuestionData _zoltarQuestionData, IExternalGenesisReputationToken _genesisReputationToken, uint256 _forkThresholdDivisor, uint256 _forkBurnDivisor) {
		require(_forkThresholdDivisor > 1, 'Zoltar fork threshold divisor must be greater than one');
		require(_forkBurnDivisor >= Constants.MINIMUM_FORK_BURN_DIVISOR, 'Zoltar fork burn divisor must be at least five');
		require(address(_genesisReputationToken).code.length != 0, 'Genesis REP token address must contain code');
		require(address(_zoltarQuestionData).code.length != 0, 'Question data address must contain code');
		zoltarQuestionData = _zoltarQuestionData;
		genesisReputationToken = _genesisReputationToken;
		forkThresholdDivisor = _forkThresholdDivisor;
		forkBurnDivisor = _forkBurnDivisor;
		universes[0] = Universe({forkTime: 0, forkQuestionId: 0, forkingOutcomeIndex: 0, reputationToken: ReputationToken(address(_genesisReputationToken)), parentUniverseId: 0});
		// Mainnet REPv2 exposes this theoretical-supply extension in addition to ERC-20.
		uint256 genesisSupply = _genesisReputationToken.getTotalTheoreticalSupply();
		require(genesisSupply != 0, 'Genesis REP missing supply: theoretical supply must be non-zero');
		require(genesisSupply <= Constants.MAX_ATTO_REP, 'Genesis REP exceeds maximum supply');
		emit UniverseInitialized(0, 0, 0, 0, ReputationToken(address(_genesisReputationToken)), 0, genesisSupply);
	}

	/// @notice Returns the universe's fork timestamp, or zero if it has not forked.
	function getForkTime(uint248 universeId) external view returns (uint256) {
		return universes[universeId].forkTime;
	}

	/// @notice Returns the fixed choice deadline, or zero for an unforked universe.
	function getForkChoiceDeadline(uint248 universeId) public view returns (uint256) {
		uint256 forkTime = universes[universeId].forkTime;
		return forkTime == 0 ? 0 : forkTime + Constants.FORK_CHOICE_TIME;
	}

	/// @notice Returns the fixed recapitalization deadline, independent of when a pool initializes.
	function getForkRecapitalizationDeadline(uint248 universeId) public view returns (uint256) {
		uint256 choiceDeadline = getForkChoiceDeadline(universeId);
		return choiceDeadline == 0 ? 0 : choiceDeadline + Constants.FORK_RECAPITALIZATION_TIME;
	}

	/// @notice Returns when this universe may fork after its parent's fixed phases and response interval.
	/// Reverts for a universe that does not exist rather than inventing a schedule for it.
	function getEarliestForkTime(uint248 universeId) public view returns (uint256) {
		if (universeId == 0) return 0;
		require(address(universes[universeId].reputationToken) != address(0), 'Unknown universe');
		return getForkRecapitalizationDeadline(universes[universeId].parentUniverseId) + Constants.FORK_RESPONSE_TIME;
	}

	/// @notice Returns the universe's REP token.
	function getRepToken(uint248 universeId) external view returns (ReputationToken) {
		return universes[universeId].reputationToken;
	}

	/// @notice Returns the universe's theoretical REP supply divided by the fork threshold divisor, rounded up.
	function getForkThresholdAttoRep(uint248 universeId) public view returns (uint256) {
		return _forkThresholdAttoRep(getUniverseTheoreticalSupplyAttoRep(universeId));
	}

	function _forkThresholdAttoRep(uint256 theoreticalSupplyAttoRep) private view returns (uint256) {
		return
			theoreticalSupplyAttoRep / forkThresholdDivisor +
			(theoreticalSupplyAttoRep % forkThresholdDivisor == 0 ? 0 : 1);
	}

	/// @notice Returns half of the universe's fork threshold, rounded up.
	function getNonDecisionThresholdAttoRep(uint248 universeId) public view returns (uint256) {
		uint256 forkThresholdAttoRep = getForkThresholdAttoRep(universeId);
		return forkThresholdAttoRep / 2 + (forkThresholdAttoRep % 2);
	}

	/// @notice Returns the universe's theoretical REP supply.
	function getUniverseTheoreticalSupplyAttoRep(uint248 universeId) public view returns (uint256) {
		if (universeId == 0 && universes[0].forkTime == 0) {
			uint256 externalSupply = genesisReputationToken.getTotalTheoreticalSupply();
			require(externalSupply <= Constants.MAX_ATTO_REP, 'Genesis REP exceeds maximum supply');
			require(externalSupply >= burnedGenesisAttoRep, 'Genesis supply below burned REP');
			return externalSupply - burnedGenesisAttoRep;
		}
		if (universeId == 0) return frozenGenesisTheoreticalSupply;
		ReputationToken token = universes[universeId].reputationToken;
		return address(token) == address(0) ? 0 : token.getTotalTheoreticalSupply();
	}

	/// @notice Forks an unforked universe on an ended question, burning the fork threshold from the caller and crediting it to migration net of the burn haircut.
	function forkUniverse(uint248 universeId, uint256 questionId, uint256 maximumThresholdAttoRep) external {
		Universe storage universe = universes[universeId];
		require(universe.forkTime == 0, 'Universe already forked');
		// getEarliestForkTime rejects a universe without a REP token.
		require(block.timestamp >= getEarliestForkTime(universeId), 'Parent fork response period is still active');
		// Intended behavior: Zoltar treats questions as global protocol objects rather
		// than binding them to a specific universe. Any ended question can force a fork
		// in any unforked universe, and downstream protocols are expected to enforce any
		// stricter universe/question relationship they require.
		require(zoltarQuestionData.questionCreatedTimestamp(questionId) > 0, 'Question does not exist');
		uint256 endTime = zoltarQuestionData.getQuestionEndDate(questionId);
		require(block.timestamp >= endTime, 'Question has not ended, so it cannot force a fork yet');
		uint256 theoreticalSupplyAttoRep = getUniverseTheoreticalSupplyAttoRep(universeId);
		// Freeze the genesis supply before the fork time switches its reads to the snapshot.
		if (universeId == 0) frozenGenesisTheoreticalSupply = theoreticalSupplyAttoRep;
		universe.forkTime = block.timestamp;
		universe.forkQuestionId = questionId;
		// A zero threshold means a zero theoretical supply.
		uint256 forkThresholdAttoRep = _forkThresholdAttoRep(theoreticalSupplyAttoRep);
		require(forkThresholdAttoRep != 0, 'Fork threshold must be non-zero');
		require(forkThresholdAttoRep <= maximumThresholdAttoRep, 'Fork threshold exceeds maximum');
		_burnRep(universe.reputationToken, msg.sender, forkThresholdAttoRep);
		// The burn reduced the theoretical supply by exactly the threshold.
		theoreticalSupplyAttoRep -= forkThresholdAttoRep;
		uint256 migrationRepBalanceAttoRep = forkThresholdAttoRep - forkThresholdAttoRep / forkBurnDivisor;
		// The initiator's uncredited admission haircut is permanently absent from
		// every child. Later REP added to the migration balance still converts 1:1.
		childUniverseTheoreticalSupplySnapshotsAttoRep[universeId] =
			theoreticalSupplyAttoRep + migrationRepBalanceAttoRep;
		migrationRepBalances[msg.sender][universeId].migrationRepBalanceAttoRep = migrationRepBalanceAttoRep;
		emit UniverseForked(msg.sender, universeId, questionId, block.timestamp, forkThresholdAttoRep, migrationRepBalanceAttoRep, theoreticalSupplyAttoRep);
	}

	/// @notice Burns the caller's REP in `universeId` without creating migration credit.
	/// @dev Escalation games use this path when their question resolves without paying
	/// the winner haircut through an own-question universe fork.
	function burnRep(uint248 universeId, uint256 amountAttoRep) external {
		require(amountAttoRep > 0, 'Burn amount zero');
		// The burn reverts for a universe without REP (a call to a codeless address) and for an amount above the
		// theoretical supply: a child token and the frozen genesis snapshot underflow, and pre-fork genesis
		// fails the supply read below once burned REP exceeds the external supply.
		_burnRep(universes[universeId].reputationToken, msg.sender, amountAttoRep);
		emit RepBurned(msg.sender, universeId, amountAttoRep, getUniverseTheoreticalSupplyAttoRep(universeId));
	}

	/// @dev Every REP burn goes through here, so it alone keeps the genesis supply accounting:
	/// before the genesis fork, reads subtract `burnedGenesisAttoRep`; after it, the frozen snapshot shrinks.
	function _burnRep(ReputationToken reputationToken, address migrator, uint256 amountAttoRep) private {
		// Genesis is using REPv2 which we cannot actually burn
		if (address(reputationToken) == address(genesisReputationToken)) {
			IERC20(address(reputationToken)).safeTransferFrom(migrator, Constants.BURN_ADDRESS, amountAttoRep);
			if (universes[0].forkTime != 0) frozenGenesisTheoreticalSupply -= amountAttoRep;
			else burnedGenesisAttoRep += amountAttoRep;
		} else {
			ReputationToken(address(reputationToken)).burn(migrator, amountAttoRep);
		}
	}

	/// @notice Returns the deterministic child universe id for `outcomeIndex`.
	function getChildUniverseId(uint248 universeId, uint256 outcomeIndex) public pure returns (uint248) {
		return UniverseIds.child(universeId, outcomeIndex);
	}

	/// @notice Deploys the child universe and REP token for a valid outcome of a forked universe; callable by anyone.
	function deployChild(uint248 universeId, uint256 outcomeIndex) public {
		Universe storage universe = universes[universeId];
		require(universe.forkTime != 0, 'Universe has not forked, so child universes are unavailable');
		require(!zoltarQuestionData.isMalformedAnswerOption(universe.forkQuestionId, outcomeIndex), 'Malformed outcome index for the universe fork question');
		uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);
		require(address(universes[childUniverseId].reputationToken) == address(0), 'Child universe already deployed for this outcome');
		ReputationToken childReputationToken = new ReputationToken{salt: bytes32(uint256(childUniverseId))}(address(this));
		uint256 childUniverseTheoreticalSupplyAttoRep = childUniverseTheoreticalSupplySnapshotsAttoRep[universeId];
		uint256 repNumber = childReputationTokenCount + 1;
		childReputationToken.initialize(childUniverseId, childUniverseTheoreticalSupplyAttoRep, repNumber);
		childReputationTokenCount = repNumber;
		universes[childUniverseId] = Universe({forkTime: 0, forkQuestionId: universe.forkQuestionId, forkingOutcomeIndex: outcomeIndex, reputationToken: childReputationToken, parentUniverseId: universeId});
		deployedChildOutcomeIndexes[universeId].push(outcomeIndex);
		emit DeployChild(msg.sender, universeId, outcomeIndex, childUniverseId, childReputationToken, childUniverseTheoreticalSupplyAttoRep);
	}

	/// @notice Returns a page of the universe's deployed child universes in deployment order.
	function getDeployedChildUniverses(uint248 universeId, uint256 startIndex, uint256 count)
		external
		view
		returns (uint256[] memory outcomeIndexes, uint248[] memory childUniverseIds, Universe[] memory childUniverses)
	{
		uint256[] storage deployedOutcomeIndexes = deployedChildOutcomeIndexes[universeId];
		uint256 iterateUntil = Pagination.sliceEnd(startIndex, count, deployedOutcomeIndexes.length);
		uint256 resultLength = iterateUntil - startIndex;
		outcomeIndexes = new uint256[](resultLength);
		childUniverseIds = new uint248[](resultLength);
		childUniverses = new Universe[](resultLength);
		for (uint256 i = startIndex; i < iterateUntil; i++) {
			uint256 resultIndex = i - startIndex;
			uint248 childUniverseId = getChildUniverseId(universeId, deployedOutcomeIndexes[i]);
			outcomeIndexes[resultIndex] = deployedOutcomeIndexes[i];
			childUniverseIds[resultIndex] = childUniverseId;
			childUniverses[resultIndex] = universes[childUniverseId];
		}
	}

	/// @notice Burns the caller's REP in a forked universe and credits it 1:1 to the caller's migration balance.
	function addRepToMigrationBalance(uint248 universeId, uint256 amountAttoRep) public {
		Universe storage universe = universes[universeId];
		require(universe.forkTime != 0, 'Universe has not forked, so migration balance cannot be added');
		// Burning more than the theoretical supply reverts: a child balance never exceeds its
		// supply, and the frozen genesis supply decrement underflows.
		_burnRep(universe.reputationToken, msg.sender, amountAttoRep);
		AddressRepMigration storage migration = migrationRepBalances[msg.sender][universeId];
		migration.migrationRepBalanceAttoRep += amountAttoRep;
		emit MigrationRepAdded(msg.sender, universeId, amountAttoRep, migration.migrationRepBalanceAttoRep, getUniverseTheoreticalSupplyAttoRep(universeId));
	}

	/// @notice Mints `amountAttoRep` of child REP to the caller in each selected outcome universe, capped per child by the caller's migration balance.
	function splitMigrationRep(uint248 universeId, uint256 amountAttoRep, uint256[] memory outcomeIndexes) public {
		require(universes[universeId].forkTime != 0, 'Universe has not forked, so migration REP cannot be split');
		require(amountAttoRep > 0, 'Split amount must be greater than zero');
		require(outcomeIndexes.length > 0, 'Select at least one outcome universe');
		AddressRepMigration storage migration = migrationRepBalances[msg.sender][universeId];
		// Fork migration intentionally duplicates the holder's migration balance across the
		// selected child universes. For example, splitting 1 parent-universe REP into the
		// Yes and No children mints 1 Yes-child REP and 1 No-child REP. The original
		// parent-universe REP is not preserved here: it has already been burned into the
		// migration balance before child-universe REP is minted.
		for (uint256 i = 0; i < outcomeIndexes.length; i++) {
			uint256 outcomeIndex = outcomeIndexes[i];
			uint248 childUniverseId = getChildUniverseId(universeId, outcomeIndex);
			// deployChild rejects a malformed outcome, so every deployed child has a valid one.
			if (address(universes[childUniverseId].reputationToken) == address(0x0))
				deployChild(universeId, outcomeIndex);
			uint256 childMigrationRepAmountAttoRep =
				migration.childMigrationRepAmountsAttoRep[childUniverseId] + amountAttoRep;
			require(childMigrationRepAmountAttoRep <= migration.migrationRepBalanceAttoRep, 'Cannot migrate more than internal balance: requested child REP exceeds sender migration REP');
			migration.childMigrationRepAmountsAttoRep[childUniverseId] = childMigrationRepAmountAttoRep;
			universes[childUniverseId].reputationToken.mint(msg.sender, amountAttoRep);
			emit MigrationRepSplit(msg.sender, universeId, outcomeIndex, childUniverseId, amountAttoRep, childMigrationRepAmountAttoRep);
		}
	}

	/// @notice Optionally adds `preparationAttoRep` to the caller's migration balance, then calls `splitMigrationRep`.
	function prepareAndSplitMigrationRep(uint248 universeId, uint256 amountAttoRep, uint256[] memory outcomeIndexes, uint256 preparationAttoRep) external {
		if (preparationAttoRep > 0) addRepToMigrationBalance(universeId, preparationAttoRep);
		splitMigrationRep(universeId, amountAttoRep, outcomeIndexes);
	}

	/// @notice Returns how much migration REP `migrator` has minted into each listed child universe.
	function getChildMigrationRepAmountsAttoRep(address migrator, uint248 universeId, uint248[] calldata childUniverseIds) external view returns (uint256[] memory amountsAttoRep) {
		AddressRepMigration storage migration = migrationRepBalances[migrator][universeId];
		amountsAttoRep = new uint256[](childUniverseIds.length);
		for (uint256 i = 0; i < childUniverseIds.length; i++)
			amountsAttoRep[i] = migration.childMigrationRepAmountsAttoRep[childUniverseIds[i]];
	}

	/// @notice Returns `migrator`'s migration REP balance in `universeId`.
	function getMigrationRepBalanceAttoRep(address migrator, uint248 universeId) public view returns (uint256 migrationRepBalanceAttoRep) {
		return migrationRepBalances[migrator][universeId].migrationRepBalanceAttoRep;
	}
}
