# INV-22 on main: the per-lot fee accumulator

This directory proves INV-22 on main `4e35331bccf864d51559617cd82986ab517b20bc`, except
for one sentence that is ambiguous on main. It neither chooses an interpretation for that
sentence nor edits the catalogue. The historical INV-22 proofs in the parent directory
cover the detachment mechanism, which main removed in #1923. They remain historical
evidence only.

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

All lines are in `solidity/contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol`
unless another file is named.

| Source | Behaviour |
| --- | --- |
| `install` `:29-45` | requires `lots != 0` and runs once (`adapter == address(0)`); it installs the cohort with every lot unclaimed and the accumulator, remainder and unallocated balance at zero (`:43`) |
| `claimBid` `:54-100` | a claimed bid returns at once (`:63`); a zero-fill bid returns after the unclaimed-bid count, before any fee collection (`:65`). Otherwise it collects the cohort position's fees (`:70`), adds them to the accumulator with the carried remainder over the lots still unclaimed (`:73-78`), pays `filledLots × feesPerLot / 1e18` (`:81-82`), removes the bid's lots (`:85`) and credits the payment to the bidder (`:97`) |
| `previewRepairAuctionPositions` `:134-172` | for an unclaimed winning bid, adds the cohort position's pending fees to a memory copy of the accumulator the same way and reports `filledLots × feesPerLot / 1e18` |
| `SecurityPoolCapitalState.sol:143` | `REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18` |

`check.py` binds the Lean model to these statements:

- It checks the `claimBid` and preview statements in source order, the scale and the installation.
- It runs an exact census across every main source:
  - every write to the four accumulator fields: `claimBid`'s five storage writes, plus the preview's write to its memory copy;
  - every code reference to `unallocatedFeesAttoEth`: the installed zero, `claimBid`'s two updates, and the state declaration with its getter tuple;
  - the single whole-cohort assignment and the single storage alias.
- It pins the two source files and the INV-22 and INV-61 property text.

`test_check.py` applies eight mutations, including a new function that credits the
unallocated balance to an account, and checks that each is rejected.

## Model and results

`Accumulator.lean` models one winning claim (`claim`) exactly as the statements above.
`Cohort.lean` follows any sequence of winning claims after `install`. Each event is one
claim of a bid with positive filled lots and the fees it collects; zero-fill and repeated
claims collect nothing and change no accumulator field.

The core invariant is `Covers`. The scaled unallocated balance equals the unclaimed lots
times the accumulator, plus the carried remainder, plus the dust left by earlier floors:

```text
1e18 × unallocated = remainingLots × feesPerLot + remainder + dust
```

An accrual preserves it. A payment preserves it and adds `(lots × feesPerLot) mod 1e18`, which
is below one scaled unit, to the dust (`claim_covers`). The same identity shows the checked
subtraction `unallocated -= ethFees` cannot underflow.

| Catalogue sentence | Status | Lean |
| --- | --- | --- |
| A claimed winning bid receives its lots’ equal per-lot share of every fee earned while those lots were unclaimed, rounded down | Proved for the accumulator reading only; see the ambiguity below | `fee_is_lots_times_accumulator`. Every lot is unclaimed from installation until its claim, and the accumulator only ever adds accruals divided over the lots still unclaimed |
| … and nothing the cohort earns afterward | Proved, with source facts | A claimed bid returns before any collection (`:63`, checked), and `claim` pays each event once. A later accrual is divided only over the lots then unclaimed |
| It never receives more than that share | **Ambiguous** | Holds by definition under the accumulator reading. Fails under the exact-share reading: see the witness |
| Fees paid plus the unallocated and still accruing fees equal everything earned | Proved | `run_covers` and `catalogue`: paid + unallocated = every collected fee. Fees still accruing in the cohort's index position are those not yet collected, by definition |
| After the last claim the unallocated fees are rounding dust: below one attoETH per claimed winning bid plus the carried remainder | Proved | `catalogue`: after all installed lots are claimed, `1e18 × unallocated = remainder + dust` with `dust ≤ claims × (1e18 − 1)` and `remainder < lots` |
| The remainder is below one attoETH while the cohort has fewer than 10<sup>18</sup> lots | Proved | `remainder_below_unit` |
| The dust stays in the ledger, owned by no account | Proved from the census | No code path reads `unallocatedFeesAttoEth` into a payment or credit; only `claimBid` updates it (`check.py`) |

Premises outside Lean:
- Every claim event is a real `claimBid` of a winning bid.
- The filled lots of all winning bids sum to the installed lots. The auction's clearing guarantees this, and the checked `remainingLots -= filledLots` would revert otherwise.
- `collected` counts the fees the cohort's index position hands over at each claim.
- The model is a source-level projection, not a bytecode refinement.

## Two readings of "that share, rounded down"

- **Exact share.** A bid's share is the exact rational sum, over the accruals while it
  was unclaimed, of `lots × added / remainingLots`, rounded down. The accumulator carries
  each accrual's division remainder into the next accrual, where it is divided over the
  lots then remaining. Lots claimed in between therefore leave part of their remainder to
  later bids. A later bid can then receive more than its exact share rounded down, which
  contradicts "It never receives more than that share."
- **Accumulator share.** A bid's share is `lots × feesPerLot / 1e18` at its claim, as
  INV-61 states. The payout equals this by construction
  (`fee_is_lots_times_accumulator`).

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

Every sentence except "It never receives more than that share" is proved on main. That
sentence is tracked as ambiguous: it fails under the exact-share reading and holds under
the accumulator reading, and neither reading is chosen here.

## Replay

```bash
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv22/Current/replay.sh
```

The replay runs the binder and its mutation tests. It then compiles `Accumulator.lean`
and `Cohort.lean` with warnings as errors, and allows only `propext`, `Classical.choice`
and `Quot.sound`.
