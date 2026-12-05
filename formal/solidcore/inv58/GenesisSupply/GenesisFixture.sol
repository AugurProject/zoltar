// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { GenesisReputationToken } from 'contracts/GenesisReputationToken.sol';
import { IExternalGenesisReputationToken } from 'contracts/IExternalGenesisReputationToken.sol';
import { Zoltar } from 'contracts/Zoltar.sol';
import { ZoltarQuestionData } from 'contracts/ZoltarQuestionData.sol';

contract GenesisSpender {
	function pull(GenesisReputationToken token, address from, address to, uint256 amount) external {
		require(token.transferFrom(from, to, amount), 'transferFrom failed');
	}

	function pullAndRevert(GenesisReputationToken token, address from, address to) external {
		require(token.transferFrom(from, to, 3), 'transferFrom failed');
		revert('enclosing revert');
	}

	function tryOverAllowance(GenesisReputationToken token, address from, address to) external returns (bool) {
		try token.transferFrom(from, to, 6) returns (bool success) {
			return success;
		} catch {
			return false;
		}
	}
}

contract GenesisFixture {
	GenesisReputationToken public immutable token;
	Zoltar public immutable zoltar;
	GenesisSpender public immutable spender;
	address public constant receiver = address(2);

	constructor() {
		address[] memory holders = new address[](2);
		holders[0] = address(this);
		holders[1] = receiver;
		uint256[] memory balances = new uint256[](2);
		balances[0] = 90;
		balances[1] = 10;
		token = new GenesisReputationToken(holders, balances);
		zoltar = new Zoltar(new ZoltarQuestionData(), IExternalGenesisReputationToken(address(token)), 2, 5);
		spender = new GenesisSpender();

		require(token.transfer(receiver, 5), 'transfer failed');
		require(token.transfer(address(this), 7), 'self transfer failed');
		require(token.approve(address(spender), 12), 'approve failed');
		spender.pull(token, address(this), receiver, 5);
		spender.pull(token, address(this), address(this), 2);
		require(!spender.tryOverAllowance(token, address(this), receiver), 'over allowance committed');
		require(token.allowance(address(this), address(spender)) == 5, 'wrong remaining allowance');
		try spender.pullAndRevert(token, address(this), receiver) {
			revert('enclosing call unexpectedly succeeded');
		} catch Error(string memory reason) {
			require(keccak256(bytes(reason)) == keccak256(bytes('enclosing revert')), 'unexpected inner failure');
		}
		require(token.allowance(address(this), address(spender)) == 5, 'rollback spent allowance');
		require(token.balanceOf(address(this)) == 80 && token.balanceOf(receiver) == 20, 'wrong endpoint');
		require(token.totalSupply() == 100 && token.getTotalTheoreticalSupply() == 100, 'wrong supply');
	}
}
