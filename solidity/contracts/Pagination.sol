// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

library Pagination {
	/// @dev The caller owns invalid-start checks and any page-size limit.
	function questionPage(uint256[] storage questions, uint256 start, uint256 count) internal view returns (uint256[] memory page) {
		uint256 end = sliceEnd(start, count, questions.length);
		page = new uint256[](end - start);
		for (uint256 i; i < page.length; i++) page[i] = questions[start + i];
	}

	function sliceEnd(uint256 startIndex, uint256 count, uint256 total) internal pure returns (uint256) {
		if (startIndex >= total) return startIndex;
		uint256 availableCount = total - startIndex;
		if (count >= availableCount) return total;
		return startIndex + count;
	}
}
