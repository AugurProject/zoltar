# INV-12 physical first-freeze inventory

The cut is the first committed coordinator freeze at
`d34bf4232f0e9e89f292bf1be529fa4435046077`. The capital ledger checkpoints
before calling index `totals()`. The coordinator takes cash from
`sealUniverse` and K from the frozen ledger getter after demand
synchronization and reporter freeze. `freeze_inventory` equates this
coordinator K with the weight of the projected inventory. The
`first_funding_freeze` adapter supplies `Journal.Cut.Represented`,
`FullAllocation.AtFreeze`, and the two readbacks for `FirstFunding.freeze`
on its first arm. The same cut can be used for a standalone freeze or a
freeze inline in a later operation.

- The proof traverses the INV-09 tree at the index's actual active,
  current and next cursors. Each branch uses its two stored child links
  and a checked `_refresh` sum. Each leaf uses its stored K and
  `Node.positionId → positions[id]`, including a backlink to the node,
  its batch, and owner. Global uniqueness of the traversed node keys
  implies uniqueness of the indexed positions. When `currentBatch == 0`,
  the current cursor is zero even when `roots[0]` is populated.
  `totals()` still reads `nodes[0].commitment` and the proof uses the
  actual zero word. Detached retirement nodes and released REP have no
  inventory entry.
- An ordinary piece uses the indexed owner and full leaf commitment.
  The special leaf is identified by the installed cohort's position ID.
  The engine's checked marginal interval bounds the clearing size. The
  difference between adjacent accepted prefixes telescopes to that
  size. Installation starts with those lots at the installed rate.
  Each committed positive materialization removes the same bid from the
  outstanding list, subtracts its fill from the ledger's remaining-lots
  word, and subtracts fill times rate at the index node. The proof
  establishes both balances by induction. Losing and repeated claims
  frame these words. A partial removal leaves exactly the other winning
  pieces. At zero remaining lots the old binding can persist and the
  node cannot contribute a live piece. `outstanding_bid_ids` uses positive
  cohort reachability to establish coverage as well as uniqueness.
- A zero clearing has no install. A funded auction can still have no
  cohort leaf at this cut after its last positive removal. These cases
  use different storage projections.

## Residual premises for applying the proof to an execution

- **Deployment and firstness.** Match the selected universe, the
  coordinator row, canonical ledger, index, settlement and reporters.
  The successful call executes both initially clear freeze arms.
  Evidence must include fork time, readiness, authorization, settlement
  return decoding, the complete checked totals return (including the REP
  arithmetic), preservation of the ledger's saved word across the
  subsequent calls, and outer commit. The tree is observed at the
  post-checkpoint totals read. An earlier ledger freeze needs its own
  saved-word provenance.
- **Index writers.** Supply the actual root slots and a complete
  traversal of their stored links, fresh and distinct node keys, live
  position backlinks and batch membership, and valid local refresh
  readbacks at that cut. The sentinel storage word must retain its
  constructor default. Completeness against all legitimately live owner
  slots, well-formed batch allocation/promotion, and positive cohort
  reachability in the active root are writer obligations. The proof
  derives root K from local refreshes and leaves, without requiring a
  root-total equality or a preassembled Journal inventory. Export's
  ledger owner-slot mapping still needs to agree with the indexed
  ordinary positions.
- **Auction writers.** Identify the installed adapter and its engine
  for the same child, the clearing and lot rate passed at installation,
  the canonical finalized bid catalogue and its correct subtree lot
  sums. Bind each bid's ordinal prefix to `_bidPrefix`, its bidder to the
  engine slot, and the marginal witness to the successful `_lotAt`
  descent in that same order. Supply all committed positive removals
  from installation through the cut, with the same bid ID, fill, rate
  and node at both writes. The ledger claimed bit and engine fees-removed
  bit must track those removals. Account for reverts and prove other
  writers frame the cohort position and its scalars, including any
  takeover suffix following materialization. Canonical wiring, complete
  writer coverage and path decoding remain execution premises.
- **Suffix.** Journal and FirstFunding still require their independent
  choice, delivery, key separation, timing and terminal-recovery
  premises after this cut.

## Focused replay

```sh
python3 -IB formal/solidcore/inv12/FreezeInventory/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 \
  --solidcore /tmp/i50-final-apply
```

The driver checks immutable source blobs, binds ordered clauses and storage
types with the native solc AST and layout, and generates the checked K
arithmetic in scratch storage. It compiles the necessary Lean dependencies
and these fixtures, with exact axiom sets per reported theorem. The fixtures
exercise three populated roots, a marginal partial fill, a losing bid, a
claim that leaves winning lots outstanding, final removal, a detached
retirement node with a nonzero stored word, the no-current-batch sentinel
with a nonempty active tree, and the FirstFunding readback. The fixtures are
Lean readback projections. Replay compiles Solidity for source binding.

## Lean 4.36 axiom delta

Under Lean 4.36 one report loses an axiom and one gains an axiom; `replay.py` pins exactly the new sets.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv12.FreezeInventory.installed_lots` | `propext, Classical.choice, Quot.sound` | `propext, Quot.sound` |
| `Inv12.FreezeInventory.cut_bid_ids` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

`Cohort.lean` and `FreezeInventory.lean` are unchanged, so both statements and proofs are the same. The proof of `installed_lots` rewrites with local lemmas and closes with `simp [Nat.min_eq_left funded]`; under Lean 4.36 that call no longer reaches `Classical.choice`. For `cut_bid_ids`, a provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies) and finds the new axiom in Lean 4.36 core: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `Std.TransOrd.compareOfLessAndEq_of_antisymm_of_trans_of_total_of_not_le` → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`. Every other report keeps its exact Lean 4.28 set.
