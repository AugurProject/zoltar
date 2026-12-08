// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

interface IShareTokenRecovery {
	function consumeSecurityPoolRecoveryCompleteSets(uint248 sourceUniverse, address holder, uint256 amountAttoShares) external returns (uint256);
	function mintCompleteSets(uint248 universeId, address account, uint256 amountAttoShares) external;
	function burnCompleteSets(uint248 universeId, address account, uint256 amountAttoShares) external;
	function burnTokenId(uint256 tokenId, address account) external returns (uint256);
}

/// @dev Minimal canonical token namespace for independent branch/recovery rights tests.
contract ShareTokenRecoveryTestPool {
	address public immutable shareToken;
	uint248 public immutable universeId;
	address public immutable parent;
	address private immutable authority;
	constructor(address token, uint248 universe, address source, address recoveryAuthority) {
		shareToken = token;
		universeId = universe;
		parent = source;
		authority = recoveryAuthority;
	}
	function securityPool() external view returns (address) {
		return authority.code.length == 0 ? address(this) : authority;
	}
	/// @dev With an account as recovery authority, this pool also stands in for the security
	/// pool and its fork coordinator, so the account consumes recovery rights through it.
	function forkController() external view returns (address) {
		return authority.code.length == 0 ? address(this) : authority;
	}
	function consumeSecurityPoolRecoveryCompleteSets(uint248 sourceUniverse, address holder, uint256 amountAttoShares) external returns (uint256) {
		require(msg.sender == authority, 'Only test recovery authority');
		return
			IShareTokenRecovery(shareToken).consumeSecurityPoolRecoveryCompleteSets(sourceUniverse, holder, amountAttoShares);
	}
	/// @dev Supply changes in this pool's universe, which only its share token's canonical ledger may make.
	function mintCompleteSets(address account, uint256 amountAttoShares) external {
		IShareTokenRecovery(shareToken).mintCompleteSets(universeId, account, amountAttoShares);
	}
	function burnCompleteSets(address account, uint256 amountAttoShares) external {
		IShareTokenRecovery(shareToken).burnCompleteSets(universeId, account, amountAttoShares);
	}
	function burnTokenId(uint256 tokenId, address account) external returns (uint256) {
		return IShareTokenRecovery(shareToken).burnTokenId(tokenId, account);
	}
	function settlement() external view returns (address) {
		return address(this);
	}
	function ledger() external view returns (address) {
		return address(this);
	}
	function questionId() external pure returns (uint256) {
		return 1;
	}
	function bookIds(uint248) external pure returns (uint64) {
		return 1;
	}
	function forkSecurityPoolTime(uint248) external pure returns (uint48) {
		return 0;
	}
	function hasLiveForkRecoveryRight(uint64, uint256, uint48) external pure returns (bool) {
		return true;
	}
	function questionForker() external view returns (address) {
		return address(this);
	}
	function systemState() external pure returns (uint8) {
		return 1;
	}
}
