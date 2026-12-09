// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IQuestionLedger, ISecurityPoolFactory } from '../../statoblast/interfaces/IQuestionLedger.sol';
import { ITwoWayConstantProductPair } from './ITwoWayConstantProductPair.sol';

interface ITwoWayConstantProductFactory {
	function securityPoolFactory() external view returns (ISecurityPoolFactory);
	function createPair(IQuestionLedger pool) external returns (ITwoWayConstantProductPair pair);
	function getPair(IQuestionLedger pool) external view returns (ITwoWayConstantProductPair pair);
	function isPair(address candidate) external view returns (bool);
}
