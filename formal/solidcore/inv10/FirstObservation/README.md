# INV-10 · First applicable observation

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator. The literal clause in
[INV-10](../../../../docs/reference/invariants.html#inv-10) is “Ordinary new
owners and imported positions have their own first applicable observation.”

[First.lean](First.lean) proves this clause for the represented executions.
The initial cutoff is the index epoch read by `_create`. The new leaf's raw
tag is zero. Insertion does not apply an ancestor's old tag to the new leaf,
even when the insertion rotates the tree. Each subsequent committed index
observation advances the epoch once. A price at or below the leaf threshold
advances its cutoff to that epoch. When the leaf is distressed, the index
reads the cutoff plus one. The proof finds the actual observation at that
epoch in the post-creation trace, proves its price was adverse, and recovers
its timestamp from the write to `observationTimes`. The timestamp gives the
compensation start, and the displayed start also applies the global restart.
Equal timestamps within a block still give distinct observation epochs.

| Theorem root | Source evidence and result |
| --- | --- |
| `ordinary_creation` | `setCommitment` and `setCommitmentWithReport` settle the owner before `authorize`. An empty slot calls index `create` and records its new ID. The active root is selected with batch zero. The leaf key uses the nested Solidity floors in `maximumHealthyPriceOf`. |
| `ordinary_split`, `same_epoch_split_clear` | The takeover guard requires a distinct receiver. An empty receiver slot calls `split`, which captures the source batch before reinserting the source. The delegate then replaces the receiver at the same threshold. The proof derives a zero-tag receiver after that detach and reinsert, including the `_reinsert` batch-selection condition. The optional healthy clear writes the same index epoch as creation. |
| `imported_position`, `fresh_seal_first`, `expired_seal_first` | The fresh child opens cohorts 1 and 2, and `importChoice` installs the position into batch zero or one of those two cohorts. During import, acceptance overwrites the cached liquidation price and deadline. Those writes leave the index report at its fresh defaults. Sealing with a fresh cache inserts the first observation with the cached price and **seal block time**. An expired cache, including expiry equality, leaves the index at epoch zero until the first subsequent operating acceptance. A healthy seal counts as the first applicable observation and advances the cutoff, so a later adverse report opens at its own epoch. |
| `retirement_move`, `replay_position_rows`, `first_observation_readback` | `requestRetirement` touches and detaches the tracked leaf from batch zero, assigns the distinct next batch, and inserts the same normalized row into that batch’s previous root. The remaining active tree has no row with the tracked ID. The ordered history preserves the key and clock across the move, follows subsequent observations of the destination, and derives an endpoint path and its `FirstResult`. |
| `observed_root` | `observeHealthy` visits the active, current and next roots. A current root exists only when its batch is nonzero. Promotion changes which batch is called current without changing the leaf's stored batch number. |
| `distinct_owner`, `distinct_leaf_at_birth` | Writing the new owner slot preserves a different owner's slot. The monotonically allocated ID differs from old IDs, and insertion into a shared destination root preserves the other leaf's effective row. The same proof applies with different destination roots, where the insertion touches only its selected root. The takeover may independently cure or resize its source before the receiver's allocation. |

## Deployed execution premises

- The source-to-model link is a manual storage and trace projection. Assume a
  canonical initialized ledger and authorized index, a fresh child for
  imports, successful committed calls, and a live, nonretired endpoint.
  Successful calls must satisfy funding, authorization, reentrancy, fork,
  minimum commitment and checked arithmetic guards. Allocation must be in
  range, and elapsed-time queries in Solidity must be at or after the opening
  timestamp. Reverted calls contribute no cache, position or observation
  writes.
- The ordinary birth report is the actual index state when `_create` reads
  `healthObservationEpoch`. The supplied initial operating deadline is the
  ledger's then-current `priceValidUntil`. Arrivals are in committed order
  and carry the liquidation price computed by the delegate, the block
  timestamp, and the deadline it writes. The projected import cache starts
  with the new ledger's defaults and includes every committed child price
  acceptance up to sealing. The operating trace includes every subsequent
  committed index observation. No global proof of feed admission, outer
  transaction execution or storage refinement is claimed.
- The leaf projection uses the actual selected root, sorted tree keys,
  consistent parent pointers and unique IDs. `Imports` represents import
  insertion and intervening tree edits. `PositionSteps` orders observations,
  edits within the tracked batch, and the active-to-next retirement request.
  The request uses the actual active path and previous next root, with
  distinct batch IDs and unique active position IDs. The request event begins
  after any preceding ledger cure. The history ends before any retirement
  execution that changes the tracked row. The request keeps the
  threshold, inherited observation tag and mutation epoch. Its retirement
  order, retained commitment and reservation writes are outside the clock
  projection. Use the actual before and after roots for each edit. Promotions
  preserve root identity under its numeric batch ID. A later tracked-leaf
  change of threshold or clock, such as a funded mutation, merge, or takeover
  penalty, requires a new boundary theorem. The package reuses INV-10's
  existing tree insertion, detach, suffix tag and committed report proofs.
  It establishes local readback and history, with global AVL preservation and
  EVM refinement remaining outside the proof.

## Focused replay

```sh
python3 -IB formal/solidcore/inv10/FirstObservation/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

Replay pins the compiler inputs and imported INV-10 proofs to the baseline.
It checks ordered clauses in typed ASTs for the index, tree, ledger and
delegate. The outer pool and coordinator are checked with parsing ASTs
because the wider import graph includes the separately versioned OpenOracle
contract. The replay compiles the necessary Lean modules in an isolated
directory and audits every local theorem and example, permitting only
`propext`, `Classical.choice` and `Quot.sound`. The endpoint fixtures apply the
creation, split and import theorems and check the opening epochs and timestamps. Creation at epoch 1 observes a
healthy quote at epoch 2, carries that tag into the next retirement root, and
opens at epoch 3 and time 20. The retiring takeover receiver in the current
batch opens at epoch 2 and time 14. A fresh import opens at epoch 1 and seal
time 11. Sealing at the deadline (12) or after it (13) opens at epoch 1 and
time 15, the first operating acceptance. Other examples cover a fresh healthy
seal, same-block recovery and relapse, and insertion under a tagged root.
