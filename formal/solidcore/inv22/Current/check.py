"""Bind the INV-22 accumulator witness to main's claimBid statements and catalogue text."""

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

DELEGATE = 'contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol'
STATE = 'contracts/statoblast/SecurityPoolCapitalState.sol'
# claimBid's fee statements, in source order.
CLAIM = [
    'if (bid.filledLots == 0) return account.positionId;',
    '(, uint256 addedEth, ) = commitmentIndex.claim(cohort.positionId);',
    'if (addedEth != 0) {',
    'uint256 scaled = addedEth * REPAIR_AUCTION_FEES_PER_LOT_SCALE + cohort.feesPerLotRemainder;',
    'cohort.feesPerLot += scaled / cohort.remainingLots;',
    'cohort.feesPerLotRemainder = scaled % cohort.remainingLots;',
    'cohort.unallocatedFeesAttoEth += addedEth;',
    'uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;',
    'cohort.unallocatedFeesAttoEth -= ethFees;',
    'cohort.remainingLots -= bid.filledLots;',
    'account.feesAttoEth += ethFees;',
]
def require(ok, message):
    if not ok:
        raise SystemExit(message)


def property_text(catalogue, ident):
    entry = re.search(rf'<details[^>]*id="{ident}".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require(entry is not None, f'Missing {ident}')
    return ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entry[1])).split())


def main(solc):
    require('Version: 0.8.39+commit.ce47f2c8.' in subprocess.check_output([solc, '--version'], text=True),
            'Expected solc 0.8.39')
    pins = json.loads((HERE / 'pins.json').read_text())
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    for ident, digest in pins['catalogue'].items():
        require(sha256(property_text(catalogue, ident).encode()).hexdigest() == digest,
                f'{ident} catalogue property changed')
    sources = {k: v for k, v in main_compiler_sources(ROOT / 'solidity').items() if not k.startswith('@')}
    for path, digest in pins['sources'].items():
        require(sha256(sources[path].encode()).hexdigest() == digest, f'Source drift: {path}')
    text = ' '.join(re.sub(r'//[^\n]*', '', sources[DELEGATE]).split())
    start = text.index('function claimBid(uint256 bidId)')
    body = text[start:text.index('function ', start + 1)]
    position = 0
    for statement in CLAIM:
        found = body.find(statement, position)
        require(found >= 0, f'claimBid statement missing or out of order: {statement}')
        position = found + len(statement)
    require('uint256 internal constant REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18;' in ' '.join(sources[STATE].split()),
            'Unexpected per-lot scale')
    # The cohort is installed once, with every lot unclaimed and a zero accumulator.
    require("require(importing && address(repairAuctionCohort.adapter) == address(0), 'Auction cohort installation unavailable');" in text
            and 'repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot, unallocatedFeesAttoEth: 0, feesPerLot: 0, feesPerLotRemainder: 0});' in text,
            'Unexpected cohort installation')
    # Only claimBid moves the accumulator or the remaining lot count.
    writes = [path for path, source in sources.items()
              if re.search(r'\b(feesPerLot|feesPerLotRemainder|remainingLots)\s*(\+|-)?=', source)]
    require(writes == [DELEGATE], f'Unexpected accumulator writers: {writes}')
    print('INV-22 accumulator statements, scale and catalogue text match main 4e35331bcc')


if __name__ == '__main__':
    main(sys.argv[1])
