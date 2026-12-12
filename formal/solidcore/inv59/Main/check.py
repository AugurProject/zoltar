"""Bind the INV-59 deferred-fee-cash model in Main.lean to main's statements and catalogue text."""

from hashlib import sha256
import html
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT / 'formal/solidcore/shared'))
from main_sources import main_compiler_sources  # noqa: E402

P = 'contracts/statoblast/'
SETTLEMENT = P + 'SecurityPoolSettlement.sol'
STATE = P + 'SecurityPoolCapitalState.sol'
LEDGER = P + 'SecurityPoolCapitalLedger.sol'
LIFECYCLE = P + 'SecurityPoolCapitalLifecycleDelegate.sol'
REPAIR = P + 'SecurityPoolCapitalRepairAuctionDelegate.sol'
INDEX = P + 'SecurityPoolCommitmentIndex.sol'
POOL = P + 'SecurityPool.sol'
COLLATERAL = 'contracts/Collateral.sol'
CONSTANTS = 'contracts/Constants.sol'
HARNESS = 'contracts/test/statoblast/CapitalLedgerHarness.sol'

# Main.lean `collect`: only Services moves a book's earned fees into the universe's owed balance.
COLLECT = [
    '(snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp, , ) = ledger.totals(bookId);',
    'if (feesAttoEth == 0) return snapshot;',
    "require(msg.sender == services, 'Uncollected settlement fees');",
    'ledger.collectFees(bookId, feesAttoEth);',
    'universes[universeId].owedCapitalFeesAttoEth += feesAttoEth;',
]
# Main.lean `withdraw`: zero owed is a no-op; otherwise only the universe's registered capital
# ledger withdraws, and it receives exactly the owed amount after the balance is cleared.
WITHDRAW = [
    'function withdrawCapitalFees(uint248 universeId) external {',
    'uint256 amount = universes[universeId].owedCapitalFeesAttoEth;',
    'if (amount == 0) return;',
    "require(msg.sender == address(securityPool().capitalLedger(universeId)), 'Only universe capital ledger');",
    '_payCapitalFees(universeId, amount);',
]
PAY = [
    'function _payCapitalFees(uint248 universeId, uint256 amount) private nonReentrant {',
    'universes[universeId].owedCapitalFeesAttoEth = 0;',
    'Collateral.send(collateralToken(), msg.sender, amount);',
]
# Main.lean `sendCollateral`: a payout of zero does nothing; any other payout first withdraws the
# ledger's own universe's owed fees, then sends.
SEND = [
    'function _sendCollateral(address recipient, uint256 amount) internal {',
    'if (amount == 0) return;',
    'ISecurityPool pool = ISecurityPool(ICapitalHost(address(this)).securityPool());',
    'pool.settlement().withdrawCapitalFees(universeId());',
    'Collateral.send(pool.collateralToken(), recipient, amount);',
]
# Main.lean `credit`: the index's unassigned remainder joins the burn queue.
CREDIT = [
    'function _creditEarnings(uint256 ethAmount) private {',
    'if (ethAmount == 0) return;',
    'pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);',
]
PROPORTIONAL = [
    'uint256 assignedEth = total == 0 ? 0 : Math.mulDiv(ethAmount, eligible, total);',
    '_creditFees(acceptedPrice, eligible, assignedEth);',
    'return ethAmount - assignedEth;',
]
# Main.lean `flush`: clear the queue, then pay it to the fixed burn address.
FLUSH = [
    'function flushBurn() external nonReentrant {',
    'uint256 amount = pendingBurnCash;',
    'pendingBurnCash = 0;',
    '_sendCollateral(Constants.BURN_ADDRESS, amount);',
]
# Main.lean `claim`: an owner's earnings are cleared, then paid to the owner's chosen recipient.
CLAIM = [
    'function claimEarnings(address recipient) external onlyDelegateCall {',
    "require(recipient != address(0) && recipient != address(this), 'Invalid earnings recipient');",
    '_settleOwner(_capitalOwner());',
    'Owner storage owner = owners[_capitalOwner()].account;',
    'uint256 ethAmount = owner.feesAttoEth;',
    'owner.feesAttoEth = 0;',
    '_sendCollateral(recipient, ethAmount);',
]
# Main.lean `Deliver` returning `none`: a transfer either moves exactly `amount` or reverts.
TRANSFER = [
    'function send(IERC20 token, address to, uint256 amount) internal {',
    'if (amount == 0) return;',
    'token.safeTransfer(to, amount);',
    "require(token.balanceOf(to) == beforeBalance + amount && token.balanceOf(address(this)) + amount == beforeSender, 'Collateral transfer amount mismatch');",
]
BURN = 'address constant BURN_ADDRESS = 0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF;'
LEAN_BURN = 'def burnAddress : Nat := 0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF'

# Census over every main source. Writes of each deferred-cash field:
OWED_WRITES = sorted([(SETTLEMENT, 'universes[universeId].owedCapitalFeesAttoEth +='),
                      (SETTLEMENT, 'universes[universeId].owedCapitalFeesAttoEth =')])
BURN_WRITES = sorted([(LEDGER, 'pendingBurnCash +='), (LEDGER, 'pendingBurnCash =')])
# Owner earnings grow only by settled index fees or repair-auction claims; only claimEarnings clears them.
FEE_WRITES = sorted([(STATE, 'account.feesAttoEth +='), (REPAIR, 'account.feesAttoEth +='),
                     (LIFECYCLE, 'owner.feesAttoEth =')])
# Every reference to the withdrawal and the payout primitive: the definitions, the ledger's one
# call, a test harness stub, and the two payouts (burn flush and owner earnings).
WITHDRAW_REFS = sorted([(SETTLEMENT, 'function withdrawCapitalFees('), (STATE, 'withdrawCapitalFees('),
                        (HARNESS, 'function withdrawCapitalFees(')])
PAY_REFS = sorted([(SETTLEMENT, 'function _payCapitalFees('), (SETTLEMENT, '_payCapitalFees(')])
SEND_REFS = sorted([(STATE, 'function _sendCollateral('), (LEDGER, '_sendCollateral('), (LIFECYCLE, '_sendCollateral(')])
# Settlement's three collateral sends: book redemption, fork recovery, owed fees.
SETTLEMENT_SENDS = ['Collateral.send(collateralToken(), recipient, cashAttoEth);',
                    'Collateral.send(collateralToken(), msg.sender, cashAttoEth);',
                    'Collateral.send(collateralToken(), msg.sender, amount);']
CAPITAL = (STATE, LEDGER, LIFECYCLE, REPAIR)


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def property_text(catalogue, ident):
    entry = re.search(rf'<details[^>]*id="{ident}".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require(entry is not None, f'Missing {ident}')
    return ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entry[1])).split())


def code(source):
    return ' '.join(re.sub(r'/\*.*?\*/', '', re.sub(r'//[^\n]*', '', source), flags=re.S).split())


def body(text, signature):
    require(text.count(signature) == 1, f'Expected one {signature}')
    start = text.index(signature)
    end = text.find(' function ', start + 1)
    return text[start:end if end >= 0 else len(text)]


def ordered(text, statements, label):
    position = 0
    for statement in statements:
        found = text.find(statement, position)
        require(found >= 0, f'{label} statement missing or out of order: {statement}')
        position = found + len(statement)


def census(sources, pattern, group=0):
    return sorted((path, m.group(group)) for path, source in sources.items()
                  for m in re.finditer(pattern, code(source)))


def verify(sources, catalogue, pins, lean):
    for ident, digest in pins['catalogue'].items():
        require(sha256(property_text(catalogue, ident).encode()).hexdigest() == digest,
                f'{ident} catalogue property changed')
    for path, digest in pins['sources'].items():
        require(sha256(sources[path].encode()).hexdigest() == digest, f'Source drift: {path}')
    settlement, state, ledger = code(sources[SETTLEMENT]), code(sources[STATE]), code(sources[LEDGER])
    ordered(body(settlement, 'function _collectFees('), COLLECT, '_collectFees')
    ordered(body(settlement, 'function withdrawCapitalFees('), WITHDRAW, 'withdrawCapitalFees')
    ordered(body(settlement, 'function _payCapitalFees('), PAY, '_payCapitalFees')
    ordered(body(state, 'function _sendCollateral('), SEND, '_sendCollateral')
    ordered(body(ledger, 'function _creditEarnings('), CREDIT, '_creditEarnings')
    ordered(body(code(sources[INDEX]), 'function creditProportionalFees('), PROPORTIONAL, 'creditProportionalFees')
    ordered(body(ledger, 'function flushBurn('), FLUSH, 'flushBurn')
    ordered(body(code(sources[LIFECYCLE]), 'function claimEarnings('), CLAIM, 'claimEarnings')
    ordered(body(code(sources[COLLATERAL]), 'function send('), TRANSFER, 'Collateral.send')
    require(BURN in code(sources[CONSTANTS]) and LEAN_BURN in lean, 'Burn address differs from Main.lean')
    require('uint256 public pendingBurnCash;' in state, 'pendingBurnCash declaration changed')
    require('function universeId() public view returns (uint248) {' in state, 'Ledger universe accessor changed')

    # The canonical ledger: each universe's registry slot is written once, in _createCapital,
    # whose only callers are the constructor and a fork child that has no ledger yet. Test stubs
    # under contracts/test/ keep their own registries and are not deployed.
    pool = code(sources[POOL])
    deployed = {path: text for path, text in sources.items() if not path.startswith('contracts/test/')}
    require(census(deployed, r'\bcapitalLedger\s*\[[^\]]*\]\s*=(?!=)') == [(POOL, 'capitalLedger[universeId] =')],
            'Unexpected capital ledger registry writes')
    require(census(deployed, r'\b_createCapital\([^)]*\)') ==
            [(POOL, '_createCapital(child)'), (POOL, '_createCapital(origin.universeId)'), (POOL, '_createCapital(uint248 universeId)')],
            'Unexpected capital ledger creation')
    ordered(body(pool, 'function prepareForkChild('),
            ["require(address(capitalLedger[child]) == address(0), 'Child already prepared');", '_createCapital(child)'],
            'prepareForkChild')

    require(census(sources, r'\S*owedCapitalFeesAttoEth\s*(?:\+=|-=|=)(?!=)') == OWED_WRITES,
            f'Unexpected owed-fee writes: {census(sources, r"[^ ]*owedCapitalFeesAttoEth[^;]*")}')
    require(not [p for p in census(sources, r'\buniverses\s*\[[^\]]*\]\s*=(?!=)|delete\s+universes|UniverseSettlement\s+(?:storage|memory)')
                 if p[0] == SETTLEMENT], 'Settlement universe record replaced or aliased')
    require(census(sources, r'\S*pendingBurnCash\s*(?:\+=|-=|=)(?!=)') == BURN_WRITES, 'Unexpected burn-queue writes')
    require(census(sources, r'\S*\.feesAttoEth\s*(?:\+=|-=|=)(?!=)') == FEE_WRITES, 'Unexpected owner-earnings writes')
    require(not [p for p in census(sources, r'delete\s+[^;]*(?:owners|account|pendingBurnCash)') if p[0] in CAPITAL],
            'Capital deferred cash deleted')
    require(census(sources, r'(?:function\s+)?\bwithdrawCapitalFees\(') == WITHDRAW_REFS, 'Unexpected owed-fee withdrawal paths')
    require(census(sources, r'(?:function\s+)?\b_payCapitalFees\(') == PAY_REFS, 'Unexpected owed-fee payment paths')
    require(census(sources, r'(?:function\s+)?\b_sendCollateral\(') == SEND_REFS, 'Unexpected capital payout paths')
    require(sorted(re.findall(r'Collateral\.send\([^;]*;', settlement)) == sorted(SETTLEMENT_SENDS),
            'Unexpected settlement collateral sends')
    require(all('Collateral.send(' not in code(sources[path]).replace(SEND[-1], '') and 'safeTransfer(' not in
                code(sources[path]).replace('repToken().safeTransfer(', '') for path in CAPITAL),
            'Capital ledger sends collateral outside _sendCollateral')


def lean_text():
    return (HERE / 'Main.lean').read_text()


def load():
    pins = json.loads((HERE / 'pins.json').read_text())
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    sources = {k: v for k, v in main_compiler_sources(ROOT / 'solidity').items() if not k.startswith('@')}
    return sources, catalogue, pins


def main(solc):
    require('Version: 0.8.39+commit.ce47f2c8.' in subprocess.check_output([solc, '--version'], text=True),
            'Expected solc 0.8.39')
    verify(*load(), lean_text())
    print('INV-59 owed-fee, payout, burn-queue and earnings statements, writer censuses and catalogue text match main 4e35331bcc')


if __name__ == '__main__':
    main(sys.argv[1])
