# INV-09 retirement accounting

The scope is the retained commitment catalogue entry at
`bac46182b979080a1e97fc8aca5b0cf0dc0eeda0`, interpreted at committed cuts
of the ordinary production paths. The proofs use symbolic word values and
the Solidity checked-arithmetic readbacks.

[RequestReturn.lean](RequestReturn.lean) connects a healthy owner's new
request to the end of the same ledger call. At one fixed comparison price,
the closing mixed eligibility plus the requested reduction equals the
opening mixed eligibility. The opening and closing values are both obtained
by the three index cursor reads. Only the opening sum needs a fit bound.

The public ledger calls `_serveRetirement(id)` after it queues the request.
Skipping service preserves the queued roots. A blocked service may touch
the leaf and promote the next cohort. Touch propagates fees and observation
tags, and promotion moves a retained-weight root between the two queued
slots. Neither changes mixed eligibility. A Ready full exit removes a leaf
whose retained weight is zero. A Ready partial exit removes the queued
retained weight and adds the same amount to the active tree, where the
repriced leaf remains healthy at the captured price. The proof uses the
ordered detach and insertion edits and the selected node for service. As
with the standalone Ready proof, applying it requires represented roots
and the incoming price key derived from the canonical pricing writer.
Freshness gates still apply when a buyer uses the mixed getter.

For a healthy owner, `healthy_cure_and_request` measures the reduction from
the settled commitment **before** the ledger decides whether to cure. The
INV-27 ledger history supplies the two prices from the same accepted report.
At a fresh price the index divides its rounded backing numerator by the
liquidation price. Because that price is at most the conservative price, a
leaf healthy at the conservative price already has support for its entire
commitment. Cure sets its healthy epoch and returns zero removed. At a stale
price the ledger skips cure. In both cases the request reads the same
commitment and economic roots. For a fresh successful call the two checked
divisions must return a word. The theorem derives the supported amount's
lower bound and the closing getter's fit.

- [Retained.lean](Retained.lean) starts at empty position storage. Each
  completed index writer has an ordered accounting-write projection.
  The proof derives the selected readbacks and the other positions' frame
  from those writes and address separation. Side writes may update the
  packed leaf word while preserving its retired byte. Induction gives
  the invariant on the decoded committed store. A live queued position
  has a target strictly below commitment and its reservation is exactly
  the difference. Creation and normal requests use their checked bounds.
  A split uses the incoming
  source's strict bound to show that any transferred target is below the
  moved commitment, including when the economic minimum changes the
  target to zero. Replace, transfer, merge and residual retirement use
  the conditional target and batch clear in `_reinsert`, followed by
  reservation sync. Residual retirement first clears its reservation while
  the incoming commitment is still intact. Queued `transferTo` clears the receiver reservation and
  assigns its new order before editing either commitment. Both commitment
  edits and the retained-target edits precede source reinsertion and sync,
  followed by receiver reinsertion and sync. Full retirement clears its
  reservation before setting the retired byte. Reverted outer calls preserve the previous book.
- [Accounting.lean](Accounting.lean) binds the retained contribution to
  the selected leaf and node of the post-request store. It checks both
  mixed-mode getter results and the exact reduction in guarded purchase
  capacity at fixed accepted price and demand. Its full and partial Ready
  theorems use the actual preview's subtraction and selected reservation,
  the checked ledger cash update, and the fresh totals getter over the
  output of that service. The full result reads the retired byte from
  the same final store, after the reservation clear and packed write.
  The partial result reads the incoming target
  into the final commitment at the rekeyed price. The demand bound refers
  to the word passed by the ledger to that preview, including when given
  an observed getter return.
- [Exports.lean](Exports.lean) derives the strict payload reduction and
  its reservation from that same settled ID, and supplies the accounting
  link for the common frozen-source cut. QueuedOrder supplies the
  positive order and identifies the raw order at that ID. SettledExports
  supplies its transport from the common cut and the child import
  accounting. The import theorem ties the observed exporting ledger and
  index, freeze cut and settled snapshot to the source used for child
  lookup. It reads both allocation counters from the installed child
  index and checks their immediate increments and final values. The leaf key
  is allocated first. In a nonempty cohort, insertion increments the node
  counter again for the branch. The final leaf's
  nonretired flag, Solidity `accountOf` commitment, retained target,
  batch, order and reservation are derived at the position installed in the
  child owner account. The same transition advances the open history.
- [Examples.lean](Examples.lean) executes a queued split with an
  economic-minimum reset and checks both selected positions and one
  unchanged position. Further fixtures check full retirement write order,
  the residual retirement clear cut, a transfer between two queued
  positions, and two imports into the same queued cohort. The import
  fixture checks both stored batches and reservations, plus the second
  import’s immediate and final allocator counters and installed leaf. The controls reject source substitution with the
  export fixed, misdelivery, an incorrect allocated ID, either mismatched
  opening counter, a retired final leaf, and an altered target.

## Execution correspondence

The source replay checks the typed writer census and relevant call
operands at the stated baseline. The Lean results consume projections of
ordinary committed calls. Applying them to a concrete execution still
requires the following evidence.

- Identify the canonical host, index, delegates, universe and owner, and
  decode their storage addresses, packed words, and live account reads.
  Match each completed writer, including nested index calls, to the
  recorded Solidity operands. The retained book, economic history and
  order history must describe the same physical index at the relevant
  cuts. For a two-position call, supply the intermediate store and
  disjointness of each block from the other positions' accounting words.
  The write lists capture the accounting order. Tree operations, fee
  updates and unrelated metadata writes are represented by scoped side
  writes. This permits grouping writes that are disjoint from the
  accounting reads. A reservation sync is projected to its point value.
  An unchanged sync has the same point read as a write of that value.
  The retained-target projection also permits same-value writes. Solidity
  `replace` preserves the target before reinsertion, as does a split when
  the target is at most the source's remaining commitment.
  A rollback restores the opening store.
- Give the successful tree edit and cache representations, actual preview
  and prefix read, reservation sync and any side-write disjointness. Getter
  construction requires checked word bounds, including the REP and full
  commitment sums that precede the healthy component of `totals()`.
  `committed_request` and `request_return_getter` measure the opening
  commitment after checkpoint and any cure. `healthy_cure_and_request`
  starts before cure. To apply it to one Solidity call, use that call's
  `isPriceValid()` result for `fresh` and supply the service branch it took.
  A stale price skips service. The `RequestService` witness by itself does
  not determine freshness. `committed_request` ends at queue insertion and reservation
  sync. `request_return_getter` uses that queued state as an intermediate
  point and reads eligibility again at ledger return after optional service. The Ready cut is after the applicable checkpoint and ends
  after the ledger rekey and cleanup, before any subsequent withdrawal
  delegate. Comparing purchase results uses the same price and demand and
  the purchase helper's ready, unforked, fresh-price and funded guards.
- For fork continuation, identify the freeze cut and actual materialization
  suffix, supply injectivity of nonempty owner slots and the represented
  reservation buckets, and resolve the coordinator's delivery to the
  canonical child. Supply the registry, observed exporting ledger and
  index, child owner position, and index cuts at opening, immediate
  allocation, insertion and final sync. Include the zero initial order
  and successful sync updates. Decode the opening cohort root from the
  same child store as the counters. Supply insertion side writes for the
  tree links and branch metadata.

## Scoped replay

Use native solc 0.8.35, Lean 4.36.0 and the checked Lean dependency roots
through INV-12 FreezeInventory, including Delivery and the pinned SolidCore
libraries. List those roots in import order.

```sh
python3 -IB formal/solidcore/inv09/RetirementAccounting/replay.py \
  --solc /path/to/solc-0.8.35 \
  --lean /path/to/lean-4.36.0/bin/lean \
  --export-imports /path/to/freeze-build /path/to/delivery-build /path/to/solidcore-lean-libs
```

Replay rebuilds ReadyExecution and the export and queue bridges in scratch
over the supplied deeper dependency objects. It compares all new public
accounting results against the exact transitive axiom report in
[axioms.txt](axioms.txt). It runs source checks and kernel checks without
starting a chain or running historical fixtures.

## Lean 4.36 axiom report

`axioms.txt` is the reviewed Lean 4.36 report; git history keeps the Lean 4.28 report it replaces (no separate copy is kept here, because the replay rejects untracked files in its dependency directories). The exact text comparison is unchanged. Only `Inv09.RetirementAccounting.DecodedCall.projects` changes, from `propext, Quot.sound` to `propext, Classical.choice, Quot.sound`.

The statement is unchanged; the migration's only edit to its proof is a `using!` closing, which adds no axioms. A provenance probe compiled against the replay's own build walks the constants that `#print axioms` visits (each declaration's type and value, including theorem bodies, and each inductive's constructors). It finds the axiom through the private lemma `FreshPosition.allocate` in Lean 4.36 core: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`.

## Main port status

Not yet replayed on main `4e35331bcc`. The runner rebuilds the INV-12
FreezeInventory, ExportInventory and PendingHistory dependencies, which still pin
earlier revisions and are not yet ported. Its version strings already expect solc
0.8.39; until those dependencies are ported it remains historical evidence.
