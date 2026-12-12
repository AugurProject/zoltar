# INV-64 from the public deposit opening

The starting observation is the effective owner's position on entry to the ledger. Its indexed account has positive commitment, records that owner, and has a maximum healthy price below the ledger's liquidation price. The result covers direct deposit, direct deposit with a health target, and either selector reached through the authorized report wrapper. For sponsorship the opening is the individual operation, after report acceptance and any earlier operations.

**A successful operation repairs the same owner and position ID.** The committed principal equals the opening principal plus the deposit, the commitment is unchanged, and the recomputed maximum healthy price meets the conservative price at a fresh timestamp. Both liquidation clocks read zero. Every other position ID retains its principal. A different owner's own live public position necessarily has a distinct ID. Token balances outside the paying owner and the ledger are unchanged.

**A stale or undersized operation reverts.** The committed projection equals the entire opening projection, preserving REP balances, position data and the two clock getters evaluated at the same timestamp. Undersized means strictly below the exact conservative-price shortfall, using the existing nested ceiling arithmetic. The theorem permits independent rejection from entry validation, the checkpoint, width or arithmetic checks, the REP pull, replacement, rekeying or the combined target update. It does not require the tentative prefix to succeed before proving rollback.

## Correspondence with the source

* The owner comes from the direct caller or the sponsor installed for the authenticated ledger self-call. The theorem reads the owner mapping and public account at that opening. Positive public commitment excludes an absent node or retired leaf. The canonical index initializes the position table to zero and allocates each position at the next nonzero ID with a fresh node. The compiler-AST census checks the Position.node assignment and both node and position counter increments. The allocation induction proves the zero sentinel and uniqueness of every nonzero position node. The addressedWrite theorem consequently maps a write to one physical leaf to exactly one position ID.
* The ordinary accounting path can accrue collateral fees and change demand. Its ledger synchronization writes the demand cache. The index allocation and root-first touch change fee and health tags. The opening uses the effective health observation read along the path. Root-first propagation preserves this effective epoch, as proved in [SettlementExecution](../SettlementExecution/README.md). Arbitrary successful checkpoint fee observations are allowed. The claim reads the same live leaf, releases no REP, and returns its positive commitment. Therefore settlement preserves the public opening ID, owner, principal, commitment, and price, and neither the free-account branch nor the healthy-position branch is possible.
* The compiler identifies one writer for the accepted price and both price caches. It uses the same canonical uncertainty for both calculations. A distressed opening has a positive liquidation price, which excludes the initial zero cache. Induction over the completed writer history gives both exact prices. The same-ID replacement sets the recomputed price and the mutation epoch. Freshness implies agreement between the ledger's liquidation price and the installed index's observed price by [ObservedPrice](../ObservedPrice/README.md). The successful clock proof uses the public index's price comparison and works for all prior clock floors. The combined selector's successful post-transfer delegatecall writes only the selected owner's target in fields outside this projection.
* Payment is parameterized by a successful transfer's unrelated-balance frame. Both configured token implementations discharge it through [LiveRescue](../LiveRescue/README.md). The replay also verifies the Yes and No token, universe and logger records. Application to an additional token requires the corresponding token behavior under the protocol's A21 accounting assumptions and actual deployment authentication under A23. The Zoltar genesis supply check alone does not establish that behavior.

The proof applies under ordinary source execution with the canonical initialized ledger, its installed index and modules, a valid multiplier and uncertainty, authentic completed price-cache, index-observation and allocation histories, and a well-formed commitment tree. The projection groups unobserved earlier and later failures into rollback outcomes. Its successful checkpoint receipt supplies arbitrary effective fee words, leaving REP principal and address ownership fixed as on the checked canonical accounting path. It proves the public-opening implication at this source boundary. Full compiled-EVM refinement and reachability of arbitrary installation or storage snapshots are separate questions. For a sponsored rejection rollback is to that operation's opening. A later getter at another block timestamp can legitimately report greater elapsed time.

## Replay

From the repository root with native solc 0.8.35, Lean 4.36.0 and Git history containing the published proof baselines:

```sh
python3 -IB formal/solidcore/inv64/PublicOpening/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35 --records /path/to/verified-records
```

The optional records directory supplies digest-checked Blockscout responses offline. The replay recompiles the canonical Solidity AST, checks the public selectors, owner resolution, checkpoint and claim path, token and clock paths, rebuilds imported Lean modules in temporary storage, and verifies all ten local theorem axiom reports.

## Lean 4.36 axiom delta

Under Lean 4.36 one report gains an axiom; `replay.py` pins exactly the larger set.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv64.PublicOpening.opening` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The statement is unchanged. The migration's proof edits in `PublicOpening.lean` replace four `simpa … using` closings with `using!`, which closes by definitional unfolding of `withCheckpointFees` (`checkpoint_preserves_positions` is `rfl`) and adds no axioms. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies). It finds the axiom through the imported `Inv64.DepositRead.prefix_settles` in Lean 4.36 core: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`. Every other report keeps its exact Lean 4.28 set.
