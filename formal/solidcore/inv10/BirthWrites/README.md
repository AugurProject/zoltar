# INV-10 birth writes

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator. This package extends
[FirstObservation](../FirstObservation/README.md) for ordinary authorization
and takeover into a newly allocated receiver slot.

- `ordinary_first` routes the caller through `_capitalOwner` and applies the
  settlement slot and free-REP writes using the claim return operands. The
  result of that slot read selects the empty branch. The model advances the
  position and node counters, writes the leaf and position, inserts into batch
  zero, and links the settled owner to the new ID. Each nonempty insertion
  also advances the node counter for its internal branch.
- `split_first` follows the target ID through the position mapping to its
  node and selected root. The verified detach supplies the source row and its
  inherited tag. The split captures the original batch, applies the source
  debit and commitment reduction, transfers the retained amount subject to
  the minimum, and reinserts a residual source. The empty receiver slot then
  selects allocation in the captured batch. The receiver replacement path
  yields a detach through `detach_read`. Freshness and root uniqueness
  identify the detached row with the allocated zero-tag leaf. The replacement
  writes final capital and reinserts into the root selected by `_reinsert`.
  Either branch of the optional clear leaves the creation mutation epoch in
  the same position entry. The distinct target owner's slot retains its ID.
- `BirthRead` ties the counter, owner slot, position entry, node entry and
  installed row to one ID. `Endpoint` recovers a path and stamped row in the
  final root of the committed history. The same row and ID feed the existing
  public `ordinary_creation` and `ordinary_split` results.

## Projection boundary

The Lean transition is a hand-written projection of the ordered writes.
Replay checks the corresponding regions in native solc typed ASTs and pins
the compiler inputs and imported proofs to the baseline. The imported replay
also checks the outer pool and fork coordinator with parsing ASTs.

The model assumes a successful committed invocation on initialized storage,
with the real caller context, settlement claim returns, report and allocation
counters. Position zero is the absent sentinel, allocated positions and nodes
are fresh and in range, and new IDs have default auction-floor and penalty
storage. The split starts from the post-cure target entry and uses the actual
debit, repaired commitment, reward, liquidation price, minimum and multiplier.
Funding, consent, guard success, bounded arithmetic and rollback are trace
premises. No index observation intervenes between the receiver allocation and
the optional clear. The split clock projection stops at that clear. Remaining
takeover accounting and source-only writes are outside the projection.

The storage projection supplies the source and replacement paths from the
actual node pointers. Live roots use distinct numeric batch IDs for active,
next and any present current batch. The selected pre-allocation root has
unique rows and its existing IDs are bounded by the old position counter.
The root model represents attachment, lazy tag propagation and balancing.
Physical node links, fee and reservation state, retirement order, Word/ABI
refinement and global tree invariants remain storage assumptions.

The later `PositionSteps` history must include every committed observation
in order and accurately represent the tracked leaf's root and supported
edits, including a retirement request if one occurs. The endpoint must be
live and unique in its root. The projected path represents the parent-chain
read used by the index, and the birth mutation epoch and default floor and
penalty fields must still apply. The imported `FirstResult` then supplies the
first applicable observation, its timestamp, compensation and display reads
for that stamped row.

## Focused replay

```sh
python3 -IB formal/solidcore/inv10/BirthWrites/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

The runner compiles in a temporary directory, treats Lean warnings as errors,
and checks the exact axiom set of each local theorem. Fixtures cover an
authenticated sponsor settling to an empty slot at epoch zero, a subsequent
healthy stamp followed by distress, and a distinct takeover receiver born at
epoch one. The takeover source moves to the active batch while the receiver
keeps the captured current batch and gets a leaf ID after the source
reinsertion allocates its internal branch. The receiver contributes 4 attoREP and receives a reward of 1. At raw price 4
and 1% uncertainty the liquidation price rounds down to 3 and the conservative
price rounds up to 5. The fixture checks the three rounded collateral factors
at the default health target. The receiver has a zero floor at the accepted epoch, so its effective conservative price is 5 and its 5 attoREP cover the requirement exactly. A floor of 6 at the same epoch makes that funding insufficient.
The separate no-clear example checks the model’s mutation-epoch readback at
liquidation price 6. That input exceeds the receiver’s health threshold and
falls outside the funded takeover domain. Allocation and clear both write
epoch 1, so that readback alone cannot distinguish the two branches.

## Lean 4.36 axiom delta

Under Lean 4.36 one report gains `Quot.sound`; `replay.py` pins exactly this delta.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv10.BirthWrites.installation_unique` | `propext` | `propext, Quot.sound` |

The axiom enters through Lean core: `installation_unique` → `Inv10.TreeClock.mem_insert` → `Lean.Grind.instIsPreorderNat` (`Init.GrindInstances.Ring.Nat`) → `Lean.Omega.combo_sat'` (`Init.Omega.Constraint`). The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
