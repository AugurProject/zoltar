"""Bind the public zero burn to both question checkpoints and the zero skip."""

import runpy
import subprocess
import sys
from pathlib import Path


def main(repo, compiler):
    here = Path(__file__).resolve().parent
    maturity = here.parent / 'Maturity' / 'bind-source.py'
    baseline = runpy.run_path(str(here.parents[1] / 'inv66' / 'bind-source.py'))['BASELINE']
    sources = {}

    def require(contract, clause):
        path = f'solidity/contracts/statoblast/{contract}.sol'
        if path not in sources:
            source = (repo / path).read_bytes()
            expected = subprocess.check_output(['git', 'show', f'{baseline}:{path}'], cwd=repo)
            if source != expected:
                raise SystemExit(f'{path} differs from {baseline}')
            sources[path] = ' '.join(source.decode().split())
        if ' '.join(clause.split()) not in sources[path]:
            raise SystemExit(f'{path} missing zero-burn clause: {clause.strip()}')

    # The inherited check pins these bodies, including operational gating,
    # selected-question lookup, maturity and the scheduled refresh branch.
    # Main inlined the ledger delegate: the entry checkpoints (updateSettlementCollateral),
    # burns, skips a zero redemption, then refreshes (_synchronizeSettlement(true)).
    require('QuestionLedger', '''
        function redeemCompleteSet(uint256 amountAttoShares) external isOperational {
            updateSettlementCollateral();
            shareToken().burnCompleteSets(universeId(), msg.sender, amountAttoShares);
            uint256 settlementCollateralRedeemedAttoEth = _redeemSecurityPoolSettlement(msg.sender, amountAttoShares);
            _synchronizeSettlement(true);
    ''')
    require('QuestionLedger', '''
        function updateSettlementCollateral() public {
            uint256 previousTimestamp = lastSettlementSecurityPoolTime;
            _synchronizeSettlement(false);
    ''')
    require('QuestionLedger', '''
        function _redeemSecurityPoolSettlement(address recipient, uint256 burnedShares) private returns (uint256 paidCashAttoEth) {
            if (burnedShares == 0) return 0;
    ''')
    require('tokens/ShareToken', '_values[i] = amountAttoShares;')
    require('tokens/ShareToken', '_requireUnseparatedBurn(account, ids[i], values[i]);')
    require('tokens/ShareToken', "require(value <= balanceOf(account, id) - spent, 'ShareToken source recovery rights already separated');")
    # ERC1155 keeps no per-token supply on main (#1926); a zero burn changes only balances.
    require('tokens/ERC1155', '_balances[ids[i]][account] = _balances[ids[i]][account] - values[i];')
    require('SecurityPoolSettlementBook', '''
        if (book.units != 0) return;
        feeRemainders[bookId] = 0;
        fundingTargets[bookId] = FundingTarget(1, 1);
    ''')
    runpy.run_path(str(maturity))['main'](repo, compiler)


if __name__ == '__main__':
    main(Path(sys.argv[1]), sys.argv[2])
