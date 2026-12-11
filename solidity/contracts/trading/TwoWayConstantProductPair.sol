// SPDX-License-Identifier: Unlicense AND MIT
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../statoblast/libraries/BinaryOutcomes.sol';
import { IQuestionLedger, SystemState } from '../statoblast/interfaces/IQuestionLedger.sol';
import { IQuestionForker } from '../statoblast/interfaces/IQuestionForker.sol';
import { IERC165 } from '../statoblast/interfaces/IERC165.sol';
import { IERC1155Receiver } from '../statoblast/interfaces/IERC1155Receiver.sol';
import { Math } from '../statoblast/openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { ITradingShareToken } from './interfaces/ITradingShareToken.sol';
import { ITwoWayConstantProductPair } from './interfaces/ITwoWayConstantProductPair.sol';
import { ERC20 } from '../ERC20.sol';
import { AuthorizationSignatures } from '../vendor/authorization/AuthorizationSignatures.sol';
import { TwoWayConstantProductMath } from './TwoWayConstantProductMath.sol';
import { TokenId } from '../statoblast/tokens/TokenId.sol';

contract TwoWayConstantProductPair is ERC20, IERC1155Receiver {
	string private constant NAME = 'Zoltar Two-Way LP';
	bytes32 private constant NAME_HASH = keccak256(bytes(NAME));
	bytes32 private constant VERSION_HASH = keccak256('1');
	bytes32 private constant PERMIT_TYPEHASH = keccak256('Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)');
	mapping(address => uint256) public nonces;

	uint256 public constant MINIMUM_LIQUIDITY = 1_000;
	address public constant MINIMUM_LIQUIDITY_LOCK = address(1);

	address public immutable factory;
	IQuestionLedger public immutable questionLedger;
	ITradingShareToken public immutable shareToken;
	uint248 public immutable universeId;
	uint256 public immutable questionId;
	uint256 public immutable invalidTokenId;
	uint256 public immutable yesTokenId;
	uint256 public immutable noTokenId;
	uint256 public immutable feeBps;

	bool private entered;

	event LiquidityInitialized(address indexed provider, address indexed recipient, uint256 yesAmount, uint256 noAmount, uint256 liquidity);
	event LiquidityAdded(address indexed provider, address indexed recipient, uint256 yesAmount, uint256 noAmount, uint256 liquidity);
	event LiquidityRemoved(address indexed provider, address indexed recipient, uint256 yesAmount, uint256 noAmount, uint256 liquidity);
	event Swap(address indexed sender, address indexed recipient, bool yesForNo, bool exactOutput, uint256 amountIn, uint256 amountOut, uint16 feeBps, uint256 resultingYesReserve, uint256 resultingNoReserve);
	event Sync(uint256 yesReserve, uint256 noReserve);
	event PredeploymentSharesQuarantined(uint256 invalidAmount, uint256 yesAmount, uint256 noAmount);

	modifier nonReentrant() {
		require(!entered, 'Reentrant call');
		entered = true;
		_;
		entered = false;
	}

	modifier beforeDeadline(uint256 deadline) {
		require(block.timestamp <= deadline, 'Deadline expired');
		_;
	}

	constructor(IQuestionLedger _questionLedger, uint256 _feeBps, address predeploymentShareSink) ERC20(NAME, 'Z2LP') {
		factory = msg.sender;
		questionLedger = _questionLedger;
		shareToken = ITradingShareToken(address(_questionLedger.shareToken()));
		universeId = _questionLedger.universeId();
		questionId = _questionLedger.questionId();
		invalidTokenId = TokenId.getTokenId(universeId, BinaryOutcomes.BinaryOutcome.Invalid);
		yesTokenId = TokenId.getTokenId(universeId, BinaryOutcomes.BinaryOutcome.Yes);
		noTokenId = TokenId.getTokenId(universeId, BinaryOutcomes.BinaryOutcome.No);
		feeBps = _feeBps;
		_quarantinePredeploymentShares(predeploymentShareSink);
	}

	/// @dev ERC-2612 support adapted from MIT-licensed OpenZeppelin Contracts v5.2.0 ERC20Permit.
	/// AuthorizationSignatures supplies the OpenZeppelin-derived EIP-712 and ECDSA operations.
	function DOMAIN_SEPARATOR() public view returns (bytes32) {
		return AuthorizationSignatures.domainSeparator(NAME_HASH, VERSION_HASH, address(this));
	}

	function permit(address owner, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external {
		require(block.timestamp <= deadline, 'ERC2612 permit expired');
		uint256 nonce = nonces[owner]++;
		bytes32 structHash = keccak256(abi.encode(PERMIT_TYPEHASH, owner, spender, value, nonce, deadline));
		require(AuthorizationSignatures.recover(AuthorizationSignatures.hashTypedData(DOMAIN_SEPARATOR(), structHash), v, r, s) == owner, 'ERC2612 invalid signer');
		_approve(owner, spender, value);
	}

	function _quarantinePredeploymentShares(address sink) private {
		uint256 invalidAmount = shareToken.balanceOf(address(this), invalidTokenId);
		(uint256 yesAmount, uint256 noAmount) = getReserves();
		if (invalidAmount == 0 && yesAmount == 0 && noAmount == 0) return;
		uint256[] memory ids = new uint256[](3);
		uint256[] memory amounts = new uint256[](3);
		ids[0] = invalidTokenId;
		ids[1] = yesTokenId;
		ids[2] = noTokenId;
		amounts[0] = invalidAmount;
		amounts[1] = yesAmount;
		amounts[2] = noAmount;
		shareToken.safeBatchTransferFrom(address(this), sink, ids, amounts, '');
		emit PredeploymentSharesQuarantined(invalidAmount, yesAmount, noAmount);
	}

	/// @dev Both ERC1155 receiver hooks reject INVALID, so the full YES and NO balances are the effective reserves.
	function getReserves() public view returns (uint256, uint256) {
		return (shareToken.balanceOf(address(this), yesTokenId), shareToken.balanceOf(address(this), noTokenId));
	}

	function tradingStatus() public view returns (ITwoWayConstantProductPair.TradingStatus status) {
		return totalSupply() == 0 ? ITwoWayConstantProductPair.TradingStatus.Uninitialized : _lifecycleStatus();
	}

	/// @dev The trading status of an initialized pair; `tradingStatus` and `_requireLifecycleOpen` share it.
	function _lifecycleStatus() private view returns (ITwoWayConstantProductPair.TradingStatus) {
		if (block.timestamp >= questionLedger.questionData().getQuestionEndDate(questionId))
			return ITwoWayConstantProductPair.TradingStatus.QuestionEnded;
		if (questionLedger.zoltar().getForkTime(universeId) != 0)
			return ITwoWayConstantProductPair.TradingStatus.UniverseForked;
		// The forker installs a fork child's continuation game in the transaction that activates it,
		// so an inactive ledger in an unforked universe is never mid-continuation.
		if (questionLedger.systemState() != SystemState.Operational)
			return ITwoWayConstantProductPair.TradingStatus.PoolInactive;
		if (
			IQuestionForker(questionLedger.questionForker()).getQuestionOutcome(questionLedger) !=
			BinaryOutcomes.BinaryOutcome.None
		) return ITwoWayConstantProductPair.TradingStatus.QuestionResolved;
		return ITwoWayConstantProductPair.TradingStatus.Open;
	}

	function initialize(uint256 yesAmount, uint256 noAmount, uint256 minLiquidity, address recipient, uint256 deadline) external nonReentrant beforeDeadline(deadline) returns (uint256 liquidity) {
		require(totalSupply() == 0, 'Already initialized');
		_requireLifecycleOpen(false);
		uint256 scale = yesAmount < noAmount ? yesAmount : noAmount;
		require(scale > MINIMUM_LIQUIDITY, 'Initial liquidity too small');
		shareToken.safeTransferFrom(msg.sender, address(this), yesTokenId, yesAmount, '');
		shareToken.safeTransferFrom(msg.sender, address(this), noTokenId, noAmount, '');
		liquidity = scale - MINIMUM_LIQUIDITY;
		require(liquidity >= minLiquidity, 'Minimum liquidity');
		_mint(MINIMUM_LIQUIDITY_LOCK, MINIMUM_LIQUIDITY);
		_mint(recipient, liquidity);
		_checkReserves(yesAmount, noAmount);
		emit LiquidityInitialized(msg.sender, recipient, yesAmount, noAmount, liquidity);
	}

	function addLiquidity(uint256 maxYes, uint256 maxNo, uint256 minLiquidity, address recipient, uint256 deadline) external nonReentrant beforeDeadline(deadline) returns (uint256 yesUsed, uint256 noUsed, uint256 liquidity) {
		_requireLifecycleOpen(true);
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		(yesUsed, noUsed) = TwoWayConstantProductMath.proportionalDeposit(yesReserve, noReserve, maxYes, maxNo);
		require(yesUsed > 0 && noUsed > 0, 'Liquidity rounds to zero');
		uint256 yesLiquidity = Math.mulDiv(yesUsed, totalSupply(), yesReserve);
		uint256 noLiquidity = Math.mulDiv(noUsed, totalSupply(), noReserve);
		liquidity = yesLiquidity < noLiquidity ? yesLiquidity : noLiquidity;
		require(liquidity > 0 && liquidity >= minLiquidity, 'Minimum liquidity');
		shareToken.safeTransferFrom(msg.sender, address(this), yesTokenId, yesUsed, '');
		shareToken.safeTransferFrom(msg.sender, address(this), noTokenId, noUsed, '');
		_mint(recipient, liquidity);
		_checkReserves(yesReserve + yesUsed, noReserve + noUsed);
		emit LiquidityAdded(msg.sender, recipient, yesUsed, noUsed, liquidity);
	}

	function removeLiquidity(uint256 liquidity, uint256 minYes, uint256 minNo, address recipient, uint256 deadline) external nonReentrant beforeDeadline(deadline) returns (uint256 yesOut, uint256 noOut) {
		require(recipient != address(this), 'Recipient is pair');
		require(liquidity > 0, 'Liquidity is zero');
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		yesOut = Math.mulDiv(yesReserve, liquidity, totalSupply());
		noOut = Math.mulDiv(noReserve, liquidity, totalSupply());
		require(yesOut >= minYes && noOut >= minNo, 'Liquidity slippage');
		// A dust position can round to zero on the scarce side. It must still exit.
		require(yesOut > 0 || noOut > 0, 'Liquidity output is zero');
		_burn(msg.sender, liquidity);
		if (yesOut != 0 && noOut != 0) {
			uint256[] memory ids = new uint256[](2);
			uint256[] memory amounts = new uint256[](2);
			ids[0] = yesTokenId;
			ids[1] = noTokenId;
			amounts[0] = yesOut;
			amounts[1] = noOut;
			shareToken.safeBatchTransferFrom(address(this), recipient, ids, amounts, '');
		} else if (yesOut != 0) shareToken.safeTransferFrom(address(this), recipient, yesTokenId, yesOut, '');
		else shareToken.safeTransferFrom(address(this), recipient, noTokenId, noOut, '');
		_checkReserves(yesReserve - yesOut, noReserve - noOut);
		emit LiquidityRemoved(msg.sender, recipient, yesOut, noOut, liquidity);
	}

	function swapExactInput(bool yesForNo, uint256 amountIn, uint256 minAmountOut, address recipient, uint256 deadline) external nonReentrant beforeDeadline(deadline) returns (uint256 amountOut) {
		amountOut = _swap(yesForNo, false, amountIn, recipient);
		require(amountOut >= minAmountOut, 'Swap slippage');
	}

	function swapExactOutput(bool yesForNo, uint256 amountOut, uint256 maxAmountIn, address recipient, uint256 deadline) external nonReentrant beforeDeadline(deadline) returns (uint256 amountIn) {
		amountIn = _swap(yesForNo, true, amountOut, recipient);
		require(amountIn <= maxAmountIn, 'Swap slippage');
	}

	/// @dev Quotes `amount` as the exact input or output, then settles the swap and returns the quoted other side.
	function _swap(bool yesForNo, bool exactOutput, uint256 amount, address recipient) private returns (uint256 quoted) {
		require(recipient != address(this), 'Recipient is pair');
		_requireLifecycleOpen(true);
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		quoted = _quote(yesReserve, noReserve, yesForNo, exactOutput, amount);
		(uint256 amountIn, uint256 amountOut) = exactOutput ? (quoted, amount) : (amount, quoted);
		uint256 tokenIn = yesForNo ? yesTokenId : noTokenId;
		uint256 tokenOut = yesForNo ? noTokenId : yesTokenId;
		shareToken.safeTransferFrom(msg.sender, address(this), tokenIn, amountIn, '');
		shareToken.safeTransferFrom(address(this), recipient, tokenOut, amountOut, '');
		(uint256 yesBalance, uint256 noBalance) = _checkReserves(yesForNo ? yesReserve + amountIn : yesReserve - amountOut, yesForNo ? noReserve - amountOut : noReserve + amountIn);
		emit Swap({sender: msg.sender, recipient: recipient, yesForNo: yesForNo, exactOutput: exactOutput, amountIn: amountIn, amountOut: amountOut, feeBps: uint16(feeBps), resultingYesReserve: yesBalance, resultingNoReserve: noBalance});
	}

	function sync() external nonReentrant {
		require(totalSupply() > 0, 'Uninitialized');
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		emit Sync(yesReserve, noReserve);
	}

	function quoteExactInput(bool yesForNo, uint256 amountIn) external view returns (uint256 amountOut) {
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		return _quote(yesReserve, noReserve, yesForNo, false, amountIn);
	}

	function quoteExactOutput(bool yesForNo, uint256 amountOut) external view returns (uint256 amountIn) {
		(uint256 yesReserve, uint256 noReserve) = getReserves();
		return _quote(yesReserve, noReserve, yesForNo, true, amountOut);
	}

	/// @dev Quotes `amount` as the exact input or output of a swap in the `yesForNo` direction.
	function _quote(uint256 yesReserve, uint256 noReserve, bool yesForNo, bool exactOutput, uint256 amount) private view returns (uint256 quoted) {
		(uint256 reserveIn, uint256 reserveOut) = yesForNo ? (yesReserve, noReserve) : (noReserve, yesReserve);
		return
			exactOutput
				? TwoWayConstantProductMath.quoteExactOutput(reserveIn, reserveOut, amount, feeBps)
				: TwoWayConstantProductMath.quoteExactInput(reserveIn, reserveOut, amount, feeBps);
	}

	function onERC1155Received(address operator, address, uint256 id, uint256, bytes calldata) external view returns (bytes4) {
		_validateReceivedShare(operator, id);
		return IERC1155Receiver.onERC1155Received.selector;
	}

	function onERC1155BatchReceived(address operator, address, uint256[] calldata ids, uint256[] calldata, bytes calldata) external view returns (bytes4) {
		require(ids.length > 0, 'Empty share batch');
		for (uint256 index = 0; index < ids.length; index++) _validateReceivedShare(operator, ids[index]);
		return IERC1155Receiver.onERC1155BatchReceived.selector;
	}

	function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
		return interfaceId == type(IERC1155Receiver).interfaceId || interfaceId == type(IERC165).interfaceId;
	}

	function _validateReceivedShare(address operator, uint256 id) private view {
		require(msg.sender == address(shareToken), 'Wrong share token');
		require(id == yesTokenId || id == noTokenId, 'Unsupported share id');
		require(totalSupply() > 0 || operator == address(this), 'Uninitialized donation');
	}

	function _requireLifecycleOpen(bool requireInitialized) private view {
		if (requireInitialized) require(totalSupply() > 0, 'Uninitialized');
		ITwoWayConstantProductPair.TradingStatus status = _lifecycleStatus();
		require(status != ITwoWayConstantProductPair.TradingStatus.QuestionEnded, 'Question ended');
		require(status != ITwoWayConstantProductPair.TradingStatus.UniverseForked, 'Universe forked');
		require(status != ITwoWayConstantProductPair.TradingStatus.PoolInactive, 'Pool inactive');
		require(status != ITwoWayConstantProductPair.TradingStatus.QuestionResolved, 'Question resolved');
	}

	function _checkReserves(uint256 minimumYes, uint256 minimumNo) private returns (uint256 yesBalance, uint256 noBalance) {
		(yesBalance, noBalance) = getReserves();
		require(yesBalance >= minimumYes && noBalance >= minimumNo, 'Balance below expected');
		emit Sync(yesBalance, noBalance);
	}
}
