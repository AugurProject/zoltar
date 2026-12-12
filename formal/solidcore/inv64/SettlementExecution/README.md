# INV-64 ordinary deposit settlement execution

Baseline `c7d3dd029ece204aeb78e2d0f8c35dd3605a4ecc`.

`executed_prefix` starts with successful evaluation of `execute`. It reads the
effective owner's pointer from the addressed ledger and resolves the node in
that ledger's installed index. INV-59's checked checkpoint applies the ordered
stop, holding, and combined vesting allocations, then its root-first touch
reads the selected leaf. The INV-59 book theorem identifies that word with the
unique effective fee of the same node. The same path supplies the ancestor
health tags. Their maximum is invariant under root-first propagation, and the
INV-64 settlement returns the same live ID and position with the derived fee
credited and the selected leaf fee cleared.

`stale` and `undersized` use the checked deposit prefix and the published
RejectedDeposit guard and rollback results. They preserve both public clock
reads at the same timestamp, the REP snapshot, and the addressed operation
entry state. `accounting_rollback` restores the projected checkpoint accounting
words and opening fee forest. For sponsorship, the inner self-call restores
the installed sponsor slot and the enclosing ledger call restores its vacant
entry slot. That outer cut follows report acceptance and any earlier items.

`successful_deposit` uses the same cut, the checked replacement arithmetic
and canonical token transfer to produce a single committed snapshot.
`rescue_writes` derives the owner's accumulated fee credit, the cleared
selected leaf, and the same-ID replacement from that snapshot's storage.
The fee projection retains a distinct sibling's effective checkpointed
share, including the remainder from root-first touch. Both public clock
reads use the committed replacement. The combined selector additionally
needs its target delegatecall to complete.

## Replay

From the repository root, install the pinned Bun dependencies for Anvil and put Lean 4.36.0 and native solc 0.8.35 on `PATH`.

```sh
python3 -B formal/solidcore/inv64/SettlementExecution/replay.py \
  --lean "$(command -v lean)" \
  --solc "$(command -v solc)"
```

The runner pins published proof dependencies, checks the current compiler
inputs and Solidity ASTs, and compares the exact axiom set of every local
theorem. The Lean fixtures cover direct expiry, sponsored rejection one
raw REP unit short, and exact backing. The two-leaf fixture distributes
the lazy root fee with a floor share to the selected owner and a remainder
to its sibling. In `full_rescue`, the committed result credits 10 to the
selected owner, clears leaf 1, retains 32 on leaf 2, and reads both clocks
as zero on the replacement at ID 1.

The Anvil fixture compiles the existing harness and production modules with
the repository's native compiler settings. It funds and opens two owners'
positions, records a second healthy observation, vests fees, and accepts an
adverse price. The harness provides price and service endpoints, and the
ledger's production fee stream creates the pending leaf credit. Both failed
transactions trace the same installed index, checkpoint-before-claim ordering,
nonzero claimed fee, same-ID `accountOf` with cleared tentative leaf fee,
and the exact mined revert payload. They preserve the persisted state and
started clock, and elapsed advances only with the timestamp. The exact-backing
transaction traces replacement and `clearLiquidation` on that same ID before
the REP transfer. The persisted state credits the vested fee and both public
clock reads return zero.

## Residual premises

For arbitrary transactions, authenticate the actual ledger, index, module
installation, decoded entry, caller, and observations at the single
`opening.frame.checkpoint`. The frame's caller is the sender of the inner
deposit, while the opening storage uses the outer operation entry's sponsor
word. In the sponsored case the wrapper must actually reach the selected
self-call. The accepted report, cached prices, multiplier, observation times,
auction floor, restart timestamp and token state must come from the same
bound universe and operation cut.

The accounting execution consumes observed service and stream returns and
the canonical allocator's ordered writes and unassigned amounts. It checks
their projected word and tag effects. Applying it still requires the live,
nonrecursive checkpoint branch, valid demand synchronization, authorized
calls, sealed index imports, and well-formed source tree weights and links.
The actual root-to-leaf push must meet its depth and child-tag arithmetic
bounds, including on siblings. Epoch words must fit their source widths and
the public elapsed subtraction must be defined. A successful suffix requires
the actual replacement, rekey and token calls to complete. Atomic rollback
uses the existing source call-frame semantics. The Anvil fixture tests concrete
execution with harness service endpoints. General bytecode refinement and
whole-protocol reachability remain outside the proof.

## Lean 4.36 axiom delta

Under Lean 4.36 six reports gain `Classical.choice` and move from `propext, Quot.sound` to `propext, Classical.choice, Quot.sound`; `replay.py` pins exactly the larger sets. They are `checked_entry` (private), `executed_prefix`, `successful_clock`, `rescue_writes` and `successful_deposit`, and the fixture `Fixtures.full_rescue`, which reaches the axiom through `rescue_writes`.

The statements are unchanged. The migration's only proof edit here closes one `simpa` in `successful_deposit` with `using!`, which unfolds `withCheckpointFees` definitionally and adds no axioms. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies). It finds the axiom in Lean 4.36 core, directly for `checked_entry` and through the imported `Inv64.DepositRead.prefix_settles` for the others: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`. Every other report keeps its exact Lean 4.28 set.
