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
# claimBid's fee statements, in source order. A claimed or zero-fill bid returns before the
# cohort's fees are collected, so neither touches the accumulator.
CLAIM = [
    'if (bid.claimed) return account.positionId;',
    'state.unclaimedRepairAuctionBids -= 1;',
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
# previewRepairAuctionPositions: an unclaimed winning bid's preview adds the cohort position's
# pending fees to a memory copy of the accumulator exactly as a claim would.
PREVIEW = [
    'if (address(adapter) != address(auction) || bid.filledLots == 0) continue;',
    'if (result.claimed) continue;',
    'aggregate = index.accountOf(cohortId);',
    'if (aggregate.ethFees != 0) feesPerLot += (aggregate.ethFees * REPAIR_AUCTION_FEES_PER_LOT_SCALE + feesPerLotRemainder) / remainingLots;',
    'result.earnedAttoEth = (bid.filledLots * feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;',
]
INSTALL = ("repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), "
           "positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot, "
           "unallocatedFeesAttoEth: 0, feesPerLot: 0, feesPerLotRemainder: 0});")
# Every write to an accumulator field, across all main sources: claimBid's five storage writes and
# the preview's write to its memory copy.
WRITES = sorted([
    (DELEGATE, 'cohort.feesPerLot +='), (DELEGATE, 'cohort.feesPerLotRemainder ='),
    (DELEGATE, 'cohort.unallocatedFeesAttoEth +='), (DELEGATE, 'cohort.unallocatedFeesAttoEth -='),
    (DELEGATE, 'cohort.remainingLots -='), (DELEGATE, 'feesPerLot +='),
])
WRITE = re.compile(r'([\w.\[\]]*\b(?:unallocatedFeesAttoEth|feesPerLot|feesPerLotRemainder|remainingLots))\s*(\+=|-=|=)(?!=)')
# Every code reference to the unallocated balance: the installed zero, claimBid's two updates and
# the state declaration with its getter tuple. No path credits it to an account.
UNALLOCATED = sorted([
    (DELEGATE, 'unallocatedFeesAttoEth: 0, feesPerLot: 0, feesPerLotRemainder: 0'),
    (DELEGATE, 'cohort.unallocatedFeesAttoEth += addedEth'),
    (DELEGATE, 'cohort.unallocatedFeesAttoEth -= ethFees'), (STATE, 'uint256 unallocatedFeesAttoEth,'),
    (STATE, 'uint256 unallocatedFeesAttoEth'),
])


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def property_text(catalogue, ident):
    entry = re.search(rf'<details[^>]*id="{ident}".*?<div class="invariant-property">(.*?)</div>', catalogue, re.S)
    require(entry is not None, f'Missing {ident}')
    return ' '.join(html.unescape(re.sub(r'<[^>]+>', '', entry[1])).split())


def code(source):
    return re.sub(r'//[^\n]*', '', source)


def body(text, signature):
    start = text.index(signature)
    end = text.find(' function ', start + 1)
    return text[start:end if end >= 0 else len(text)]


def ordered(text, statements, label):
    position = 0
    for statement in statements:
        found = text.find(statement, position)
        require(found >= 0, f'{label} statement missing or out of order: {statement}')
        position = found + len(statement)


def verify(sources, catalogue, pins):
    for ident, digest in pins['catalogue'].items():
        require(sha256(property_text(catalogue, ident).encode()).hexdigest() == digest,
                f'{ident} catalogue property changed')
    for path, digest in pins['sources'].items():
        require(sha256(sources[path].encode()).hexdigest() == digest, f'Source drift: {path}')
    text = ' '.join(code(sources[DELEGATE]).split())
    ordered(body(text, 'function claimBid(uint256 bidId)'), CLAIM, 'claimBid')
    ordered(body(text, 'function previewRepairAuctionPositions('), PREVIEW, 'preview')
    require('uint256 internal constant REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18;' in ' '.join(sources[STATE].split()),
            'Unexpected per-lot scale')
    # The cohort is installed once, with every lot unclaimed and a zero accumulator.
    require("require(importing && address(repairAuctionCohort.adapter) == address(0), 'Auction cohort installation unavailable');" in text
            and INSTALL in text and "lots != 0" in body(text, 'function install('),
            'Unexpected cohort installation')
    writes = sorted((path, ' '.join(m.group(0).split())) for path, source in sources.items()
                    for m in WRITE.finditer(code(source)))
    require(writes == WRITES, f'Unexpected accumulator writes: {writes}')
    references = sorted((path, ' '.join(m.group(0).split())) for path, source in sources.items()
                        for m in re.finditer(r'[^\s(;{,]*\s*unallocatedFeesAttoEth[^;\n]*?(?=[;)}\n])', code(source)))
    references = sorted((path, ref.split(' = ')[0] if ' = ' in ref else ref) for path, ref in references)
    require(references == UNALLOCATED, f'Unexpected unallocated-fee references: {references}')
    cohorts = sorted((path, ' '.join(m.group(0).split())) for path, source in sources.items()
                     for m in re.finditer(r'RepairAuctionCohort storage \w+ = [^;]+;|\brepairAuctionCohort\s*=[^=][^;]*;|delete\s+repairAuctionCohort', code(source)))
    require(cohorts == sorted([(DELEGATE, INSTALL), (DELEGATE, 'RepairAuctionCohort storage cohort = repairAuctionCohort;')]),
            f'Unexpected cohort writes or aliases: {cohorts}')


def main(solc):
    require('Version: 0.8.39+commit.ce47f2c8.' in subprocess.check_output([solc, '--version'], text=True),
            'Expected solc 0.8.39')
    pins = json.loads((HERE / 'pins.json').read_text())
    catalogue = (ROOT / 'docs/reference/invariants.html').read_text()
    sources = {k: v for k, v in main_compiler_sources(ROOT / 'solidity').items() if not k.startswith('@')}
    verify(sources, catalogue, pins)
    print('INV-22/INV-61 accumulator, preview and census statements, scale and catalogue text match main 4e35331bcc')


if __name__ == '__main__':
    main(sys.argv[1])
