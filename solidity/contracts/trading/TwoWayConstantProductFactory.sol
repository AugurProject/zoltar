// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Create2Address } from '../Create2Address.sol';

import { IQuestionLedger, ISecurityPoolFactory } from '../statoblast/interfaces/IQuestionLedger.sol';
import { IShareToken } from '../statoblast/interfaces/IShareToken.sol';
import { TwoWayConstantProductPair } from './TwoWayConstantProductPair.sol';
import { PredeploymentShareSink } from './PredeploymentShareSink.sol';
import { ITwoWayConstantProductPair } from './interfaces/ITwoWayConstantProductPair.sol';
import { TwoWayConstantProductMath } from './TwoWayConstantProductMath.sol';

contract TwoWayConstantProductFactory {
	ISecurityPoolFactory public immutable securityPoolFactory;
	uint256 public immutable feeBps;
	address public immutable predeploymentShareSink;
	mapping(IQuestionLedger => ITwoWayConstantProductPair) public getPair;
	mapping(address => bool) public isPair;

	event PairCreated(IQuestionLedger indexed questionLedger, IShareToken indexed shareToken, uint248 indexed universeId, ITwoWayConstantProductPair pair, uint256 feeBps);

	constructor(ISecurityPoolFactory _securityPoolFactory, uint256 _feeBps) {
		require(address(_securityPoolFactory) != address(0), 'Security pool factory is zero');
		require(_feeBps < TwoWayConstantProductMath.BPS_DENOMINATOR, 'Invalid fee');
		securityPoolFactory = _securityPoolFactory;
		feeBps = _feeBps;
		predeploymentShareSink = address(new PredeploymentShareSink());
	}

	function createPair(IQuestionLedger pool) external returns (ITwoWayConstantProductPair pair) {
		(IShareToken shareToken, uint248 universeId) = _validateCanonicalPool(pool);
		pair = getPair[pool];
		if (address(pair) != address(0)) return pair;
		bytes32 salt = keccak256(abi.encode(pool));
		pair = ITwoWayConstantProductPair(address(new TwoWayConstantProductPair{salt: salt}(pool, feeBps, predeploymentShareSink)));
		getPair[pool] = pair;
		isPair[address(pair)] = true;
		emit PairCreated(pool, shareToken, universeId, pair, feeBps);
	}

	function predictPair(IQuestionLedger pool) external view returns (address predicted) {
		bytes32 salt = keccak256(abi.encode(pool));
		bytes32 initCodeHash = keccak256(abi.encodePacked(type(TwoWayConstantProductPair).creationCode, abi.encode(pool, feeBps, predeploymentShareSink)));
		predicted = Create2Address.predict(address(this), salt, initCodeHash);
	}

	/// @dev Returns the canonical ledger's immutable share token and universe.
	function _validateCanonicalPool(IQuestionLedger pool) private view returns (IShareToken shareToken, uint248 universeId) {
		require(address(pool) != address(0), 'Question ledger is zero');
		require(address(pool.securityPoolFactory()) == address(securityPoolFactory), 'Wrong security pool factory');
		bytes32 originId = securityPoolFactory.getQuestionLedgerOriginId(pool);
		universeId = pool.universeId();
		require(address(securityPoolFactory.getQuestionLedger(originId, universeId)) == address(pool), 'Noncanonical question ledger');
		shareToken = pool.shareToken();
		require(address(shareToken.canonicalQuestionLedgerByUniverse(universeId)) == address(pool), 'Noncanonical share pool');
	}
}
