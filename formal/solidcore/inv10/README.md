# INV-10 · Distress age after a bid claim

The [same-bid comparison](Comparison/README.md) derives the standalone clock for a healthy receiver that first becomes distressed at the merge. The comparison covers equality at both rounded thresholds.

This package checks the [current catalogue entry](../../../docs/reference/invariants.html#inv-10)
against main `4e35331bccf864d51559617cd82986ab517b20bc`. The snapshot check accounts for the branch's
one test-harness file (`f8787e6eb6`) by content; it is outside the compiled closure.

## Clause coverage

| Catalogue clause | Result |
| --- | --- |
| First winning claim into an empty slot inherits the cohort's adverse history | `split_inherits` preserves the effective health epoch, adverse observation, displayed start and elapsed time. The index copies the two epoch fields individually. The new ID has zero floor and penalty. The cohort has no merge floor. `aligned_lot_price` proves that every positive number of installed lots has the identical health threshold, with both Solidity floors preserved. |
| A merge never imports the lots' distress age | `merge_independent` uses only the receiver's clock inputs. The bidder comes from the auction record. The public batch has no caller ownership check, so a bidder and a third party claiming in the same prestate at the same time run the same clock transition. |
| An open liquidation stays open when the merge leaves the receiver distressed, and paid penalty keeps counting | `still_distressed` preserves the observation, start, elapsed and the penalty read for that observation. The calculation of available reward subtracts that payment from the newly vested amount, including when the transfer increases principal. Compare the clocks at a fixed block timestamp and oracle state. |
| A receiver healthy at the latest observation that becomes distressed gets a fresh hour from the merge | `newly_distressed` covers the receiver stamped with the current epoch. Both epochs become its predecessor, so the latest report is the adverse observation. The merge floor is the current block time and the penalty record is deleted. `fresh_vesting` and `full_vesting_requires_hour` give zero immediately and full vesting at 3,600 seconds, strictly below full before then for positive principal. `merge_no_faster_than_split` compares the time-based vesting on equal principal with an already-distressed standalone lot at the same time. |
| A fresh healthy merge clears the clock | `healthy_merge_clears` uses the ledger's strict expiry check and the operating invariant that the latest observed price equals the ledger liquidation price. Both accessors return zero and the receiver stores the current epoch even when its old floor remains in storage. |
| Ordinary new and imported positions get their own first applicable observation | `new_position` covers the zero tag and current mutation epoch installed by `_create`, including ordinary splits and imports. Healthy observations stamp the current epoch. `next_adverse` gives the first adverse epoch after creation or the last healthy stamp. Child reports accepted during import do not stamp positions. If a valid child price exists at activation, sealing triggers its first applicable observation at activation. |
| Returning to the same price does not reconstruct prior distress age | `same_price_relapse` gives a strictly newer adverse epoch after an intervening recovery, even when timestamps are equal within a block. `continuous_relapse` preserves the first post-recovery adverse epoch and compensation start across a finite run of adverse reports. `next_adverse` also applies after a fresh healthy merge. |

The hour applies to the **vesting fraction**, with the contract's integer
rounding. The proof does not compare absolute rewards across differently
sized or collateralized positions, or establish that a takeover can
execute at every elapsed time. `liquidationStarted` also takes the maximum
with the global price restart timestamp. `liquidationElapsed` and the
takeover quote use the per-position start without that global clamp.

For `continuous_relapse`, the live position keeps a fixed threshold and
receives consecutive accepted reports without intervening position mutations.
Each adverse report leaves the recovered clock intact, and the observation-time
mapping retains the first adverse report's timestamp. That timestamp bounds
the old merge floor and stays the compensation start for every finite prefix
of the adverse run. The display start is the maximum of that timestamp and
the latest global restart.

`relapse_abca` evaluates four reports through the projection. Adverse A and
healthy B share a block, C opens a new interval at epoch 3 and time 20, and
the return to A after expiry retains epoch 3 and compensation start 20.
The restart at time 4000 moves the display start to 4000. At time 4010,
compensation has accrued for 3990 seconds.

## Source correspondence and reachability

- `claimRepairAuctionBids` checkpoints fees and demand, then delegates each slot
  to `SecurityPoolCapitalRepairAuctionDelegate.claimBid`, which first calls
  `SecurityPoolRepairAuction.claimBid`. The auction owns the claimed flag and
  reports a repeat; fees come from the cohort's per-lot accumulator.
  `takeOverRepairAuctionBid` uses the same claim helper before a separate
  takeover. The boundary here is the helper's return. The repeat branch
  returns the bidder's current slot without moving lots, and the zero-fill
  branch (already marked claimed by the auction) decrements the unclaimed count without moving a
  position. The public checkpoint may still change fee state. For a first
  positive fill, `_settleOwner` credits fees and released REP and drops a
  dead pointer. A live receiver retains its ID and ownership.
- The canonical coordinator installs the cohort from the finalized
  auction's lot count and lot amounts. The adapter returns bidder and fill
  from that same auction. Installation enforces the REP grid and funds
  the active cohort, and a claim subtracts exactly the fill from remaining
  lots. `lot_accounting` and `capital_conserved` cover the debit and credit
  on REP and commitment including the last claim. The claim moves indexed
  principal within ledger custody. Its fee path collects cohort fees,
  detaches the bid's share through the auction engine, and credits the
  bidder's fee account. Fee apportionment belongs to INV-61 and is outside
  this clock projection.
- [INV-62](../inv62/README.md) supplies the live receiver and retirement
  frame. For pending positions, the exact added commitment goes to both
  commitment and retained commitment, leaving their difference and hence
  retirement reservation unchanged. The receiver is reinserted with
  `maximumHealthyPriceOf` on the combined balances. The new-slot branch
  instead uses the cohort leaf's unchanged price, including for its last
  share. Neither branch starts a new retirement request.
- [INV-64](../inv64/README.md) supplies the fresh-price and healthy-mutation
  boundary. The canonical accept path restarts the display clock when the
  prior price expired, then observes the newly cached liquidation price
  in an operating index. The current mutation stamp clears the adverse
  observation independently of old floors. At expiry a healthy merge can
  mask distress via the price comparison, but it does not write that
  mutation stamp.
- The projection assumes a canonical initialized ledger, its authorized
  index and adapter, sealed imports for the claim, nonaliased live position
  leaves, an initialized active cohort, and an owner mapping that points to
  the bidder's settled position or zero. The cohort is not a bidder slot
  and cannot be a takeover source. Its clock fields therefore cannot receive
  a merge floor or takeover penalty. Ordinary creation uses a monotonically
  allocated ID, so a fresh receiver has default floor and penalty mappings.
- The tree assumption is that each live leaf's effective observation is
  the maximum along its path, with root-first `_touch` materializing that
  maximum and tree rekeys preserving it and other owners' observations.
  `_observeHealthy` tags the eligible price suffix of each live tree.
  Tags and mutation epochs are bounded by the current observation epoch.
  Before epoch one, the default observed price is zero, so the merge
  decrement cannot execute at epoch zero. Timestamps are monotone, prior
  floors are no later than the merge, and a later adverse report is no
  earlier than the old floor. For the later report the display restart is
  also at most its timestamp.
- The proof models successful checked arithmetic with natural numbers.
  Positive amounts, finite ID, epoch, timestamp and word ranges, split
  proportionality, and the remaining Solidity guards constrain successful
  executions. If any step reverts, EVM rollback applies at the call
  boundary, including the claimed flag, accounting and clock writes.

All catalogue clauses are covered under these representation and
reachability assumptions. This is a source-bound Lean projection, with
manual correspondence for the call graph and tree operations. It does
not prove bytecode refinement, global preservation of the AVL or
owner-pointer invariants, auction clearing or fee allocation, or
reachability of every projected state. The same-price result concerns the
liquidation observation and clock. The stored penalty is keyed by
observation **timestamp**, while the merge that restarts on the same
report specifically deletes the stored penalty.

## Replay

From the repository root, with native Solidity 0.8.39 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv10/replay.py --solc /path/to/solc-0.8.39 --lean /path/to/lean
```

Replay checks the catalogue and tracked Solidity snapshot against the
baseline, compiles the current contract roots, verifies bytes for each
compiler input and checks ordered clauses in the typed AST bodies.
It generates the Lean constants from the Solidity declarations and checks
the listed theorem axioms in a temporary directory.
