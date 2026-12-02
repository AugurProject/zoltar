# INV-09 Ready service leaf frame

[ServiceFrame.lean](ServiceFrame.lean) composes the current decoded commitment-tree mutations with the service demand proof. Its input is the three live roots as read by Ready preview, and its output is the three live roots after the ledger's service suffix.

- A nonempty current cohort stays current. With an empty current cohort, a nonempty next cohort becomes current and the fresh next cohort is empty. When both are empty, both stay empty and neither admits a queued removal. Promotion preserves the concatenated live leaves exactly.
- The queued leaf is detached from its post-promotion cohort and that root is repaired. The resulting roots determine the multiset of other leaves. Full retirement leaves those roots as the final result and returns a zero boundary ID.
- Partial retirement writes the target as commitment. The first reinsertion clears retained commitment, sets batch zero and inserts the leaf in active at its old key. The ledger reads the interim boundary by the original position ID. It reprices with the same REP and target commitment, detaches and repairs active, then inserts the repriced leaf and repairs active again. Cancellation of the interim leaf in the two permutations recovers the same multiset of other leaves.
- `ReadyEdit.frame` derives the whole pre-service permutation and `Service.FinalTree`, ties the selected leaf's node key to the requested position ID and returns that ID on the partial branch. `partialBoundary` preserves the node key. `ReadyEdit.unchanged_others` preserves complete projected leaf records with multiplicity at all other position IDs. `ready_service_preserves_demand` applies the existing service theorem to these derived permutations at the ledger's accepted price and demand.

## Decoding obligations

The Lean theorems are conditional on decoded successful execution. To apply them to storage, a caller must resolve the requested position's `positions[id].node`, its inverse leaf `positionId`, REP and batch, and identify the same live leaf in the preview and in the queued detach after touch and promotion. Ready preview's checked reads, checked reduction and writer-key certificate are inherited premises. The active root is batch zero. Promotion with nonempty next requires a successful uint96 increment and an empty root at the fresh successor batch. The no-current branch resets the current ID even if next is also empty.

The mutation premises describe realized detach paths, successful ordered insertions and repairs from the matching snapshots. The correspondence must establish the decoded children and root readbacks, preservation of untouched economic leaf fields across touch, reservation sync and liquidation cleanup, and stable position IDs across the suffix. It must also identify the interim account read as the same live leaf with the retained target and unchanged REP, and match the ledger's checked price to the final write. When interpreting a partial result as the unique live leaf for that position ID, use storage's uniqueness and disjointness of live roots. The permutation argument itself permits multiplicities.

The checker pins the production compiler input closure to `c11e5e56f5dfa5499cbebcab6130d6d550693f99`, runs the current preview/layout and service bindings, and checks the mutation body hashes, promotion and ledger-triggered replacement. Source binding detects drift. Concrete EVM execution, cache refresh readbacks, allocation and batch freshness, fee/accounting fields, and blocked or reverting paths are outside this proof. The result is a full-weight demand bound over decoded final leaves at the preview price, with no post-service query assumed.

## Focused replay

Run from the checkout root with a checked base INV-09 cache containing `Completion.olean` and its imports, plus the generated `CurrentSource.lean`. The checker compares that generated source with the current projection and uses the caller-supplied checked objects. It compiles the service and mutation dependencies and the new frame in a temporary directory, then audits the frame's transitive axioms.

```bash
python3 formal/solidcore/inv09/ServiceFrame/check.py \
  --solc /tmp/zoltar-solc-0.8.35 \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean \
  --imports /tmp/inv09-service-checked.hYwKb0
```
