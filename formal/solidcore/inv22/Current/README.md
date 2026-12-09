# INV-22 on main: an ambiguous rounding clause

This directory records that one sentence of INV-22 is ambiguous on main
`4e35331bccf864d51559617cd82986ab517b20bc`. It neither chooses an interpretation nor
edits the catalogue. It is not a proof of INV-22. The historical INV-22 proofs in the
parent directory cover the detachment mechanism, which main removed in #1923.

## Clause

[Catalogue](../../../../docs/reference/invariants.html#inv-22) at `4e35331bcc`,
`docs/reference/invariants.html:2064`, verbatim:

> A claimed winning bid receives its lots’ equal per-lot share of every fee the cohort
> earned while those lots were unclaimed, rounded down, and nothing the cohort earns
> afterward. It never receives more than that share. Fees paid to claimed bids plus the
> cohort’s unallocated and still accruing fees equal everything the cohort earned. After
> the last claim, the unallocated fees are only rounding dust: less than one attoETH per
> claimed winning bid, plus the carried accumulator remainder, which is below one attoETH
> while the cohort has fewer than 10<sup>18</sup> lots. That dust stays in the capital
> ledger, owned by no account.

INV-61 (`docs/reference/invariants.html:2135`) describes the same payout as "its lots
times the per-lot accumulator, rounded down (see INV-22)".

## Source

`SecurityPoolCapitalRepairAuctionDelegate.claimBid` (lines 54-100; fee statements 70-97) accrues the fees
earned since the previous claim, then pays the claimed bid:

```solidity
uint256 scaled = addedEth * REPAIR_AUCTION_FEES_PER_LOT_SCALE + cohort.feesPerLotRemainder;
cohort.feesPerLot += scaled / cohort.remainingLots;
cohort.feesPerLotRemainder = scaled % cohort.remainingLots;
...
uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;
```

`check.py` checks these statements in order and the `1e18` scale. It also checks the
one-time cohort installation, which sets every lot unclaimed and the accumulator to zero,
and that only this delegate writes the accumulator fields. It pins the two source files
and the INV-22 and INV-61 property text.

## Two readings of "that share, rounded down"

- **Exact share.** A bid's share is the exact rational sum, over the accruals while it
  was unclaimed, of `lots × added / remainingLots`, rounded down. The accumulator carries
  each accrual's division remainder into the next accrual, where it is divided over the
  lots then remaining. Lots claimed in between therefore leave part of their remainder to
  later bids. A later bid can then receive more than its exact share rounded down, which
  contradicts "It never receives more than that share."
- **Accumulator share.** A bid's share is `lots × feesPerLot / 1e18` at its claim, as
  INV-61 states. The payout equals this by construction
  (`fee_is_lots_times_accumulator`). The remaining sentences of the clause, conservation
  and the dust bound, are not proved here.

## Witness

`Accumulator.lean` checks the following with `decide`, on the bound statements. The
cohort has 10<sup>9</sup> + 1 lots in two bids of 10<sup>9</sup> and 1 lots.

1. The large bid is claimed when the cohort has earned 10<sup>9</sup> attoETH, and is
   paid 999,999,999.
2. The one-lot bid is claimed after one more attoETH, and is paid 2.
3. Its exact share is 10<sup>9</sup>/(10<sup>9</sup> + 1) + 1 =
   (2·10<sup>9</sup> + 1)/(10<sup>9</sup> + 1), whose floor is 1.
4. Total payouts equal total earnings (10<sup>9</sup> + 1), and nothing remains
   unallocated, so no value is created.

Prerequisites: the witness assumes the cohort can reach these lot counts and accrual
amounts. It exercises the source-bound model, not deployed bytecode.

## Status

Under the exact-share reading the second sentence fails. Under the accumulator reading it
holds by definition. Neither reading is chosen here, and the clause is tracked as
ambiguous. The rest of INV-22 (conservation and the dust bound) still needs a current
proof for main's accumulator.

## Replay

```bash
python3 -B formal/solidcore/inv22/Current/check.py /path/to/solc-0.8.39
lean -DwarningAsError=true formal/solidcore/inv22/Current/Accumulator.lean
```
