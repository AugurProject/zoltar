# INV-09 incoming writer history

`History.incomingKey` derives the Service `WriterKey` for the live words
observed at the selected `Leaf.id`. The induction starts with an empty index
and uses the same ledger multiplier throughout. The service corollary
`successful_service_preserves_demand_from_history` supplies this key to the
existing demand theorem.

## Committed writer projection

The book is local to one ledger and keyed by index position ID, which is also
the tie-break component of a leaf key. `_create` increments `lastPositionId`
and allocates a fresh node with the same `positionId`; it then binds that ID
to the node in `positions`. The deployment path in
`SecurityPool._createCapital` creates a fresh index clone
(`SecurityPoolBoundClones.create`, bound to the new ledger), whose
initializer only sets the next batch. Ledger initialization accepts only the
security pool, runs once and sets the index. Each economic
index entry point is restricted to that ledger, including internal calls
to the public `replace` and `cure`. The ledger uses fixed lifecycle and
repair-auction delegate implementations. Their host getter calls read the
same ledger's multiplier, which on main is clone-bound code word 4
(`securityMultiplierBps()`), has no storage slot and so no writer; the
ledger's own replacement uses the same getter. A fork import prices with the
child getter.

| Projected step | Successful source path and price operands |
| --- | --- |
| Create | Lifecycle `authorize` uses owner free REP plus old REP and the authorized commitment; `importChoice` uses the imported REP and commitment with the child's multiplier. |
| Replace | Lifecycle authorization forwards its computed tuple through `_replaceAndClear`. Ledger `_deposit` passes the existing ID, old REP plus amount and unchanged commitment to `_replace`. Lifecycle `withdrawPrincipal` passes the same position, old REP less pledged withdrawal and unchanged commitment. Index `cure` prices its remaining commitment with unchanged REP and the multiplier from the lifecycle caller, including a cure invoked within takeover. |
| Takeover | `takeOver` reads the source after the index's optional cure. It computes the source price on source REP less debit and source commitment less the moved commitment. `_transferTakeoverPosition` splits into a fresh ID or transfers to the distinct existing receiver. The final receiver replacement uses its original REP plus free REP and takeover reward, and original commitment plus moved commitment. This groups the transfer and the final receiver reprice in one step. A fully depleted source leaves the live book. |
| Remove | Zero-remaining cure replaces with zero REP and commitment and inserts no live leaf. Full Ready retirement detaches and marks the position retired. Historical claim data may persist after removal. |
| Partial retirement | Ready `retire` temporarily writes the retained target as commitment at the old price with unchanged REP. `_reinsert` clears the target and moves it to batch zero. The only caller, ledger `_serveRetirement`, reads the new amounts at the same ID and calls `_replace`, with no intervening external callback. The projected step uses the final checked price. A failed replacement cannot commit the temporary state. |
| Install auction | `install` imports the aggregate at a fresh ID with REP and commitment equal to the installed count times the respective per-lot words. It stores a checked per-lot price, requires exact first division via `mulmod`, and remembers the ID, count and per-lot terms. |
| Materialize | `claimBid` (main's single claim entry point) uses positive filled count times those same per-lot words and decrements the same remaining count. The index subtracts both amounts from the cohort, leaving its price word untouched. `LotTerms.subtract` gives the residual words from the actual subtractions. A positive residual keeps its original lot certificate, and a zero residual keeps the descriptor without a live leaf. A fresh winner uses the cohort's copied price and the filled count. A merged winner uses a checked price computed on the receiver's resulting balances; a healthy merge may also clear the receiver's liquidation clock, which is metadata. Repeated and zero-fill claims leave the economic projection alone. |
| Metadata | Queueing and promotion change cohort, target and reservation metadata. Settlement and claim, fee credits, health observations, liquidation clock changes and import opening/sealing preserve each live position's three economic words. A blocked service may touch or promote but does not reduce commitment. AVL refreshes write aggregate words on branch nodes. Touch, detach, rotations and reinsertion preserve surviving leaf identity and economic words except for the explicit writers above. |

The auction aggregate is installed separately from the owner slots and never
assigned to one. Owner operations go through settlement, which rejects the
adapter. Direct service and index takeover reject the cohort ID. Materialization
reads this ID from the retained descriptor and uses either a fresh position
or an owner slot. On successful writes, Solidity's checked arithmetic supplies
the nonnegative subtraction and addition equations used here. The census checks
the Solidity declaration IDs for leaf writes, whole-slot creation, bindings and
cohort writes, checks that the multiplier is clone word 4 with no state
variable, and reuses Service's index call census. The source pin covers
the bodies used to interpret these writes, including the distinction between
branch refresh and live leaf mutation.

## Remaining premises

- The source-to-history correspondence is an audit of the pinned Solidity
  paths. Lean takes the projected successful history and the binding of the
  selected live leaf's ID, REP, commitment and price to that book. It does not
  extract those facts from an arbitrary EVM trace or storage snapshot.
  The projection abstracts authorization, checked word bounds for products and
  transfers, global ID freshness after removal, and the single-install guard.
  The live book uses ID-local updates and carries unchanged entries through
  later writes. Successful pricing uses Service's existing arithmetic model
  of floor `mulDiv`.
- Service still takes the linked cohort reads, leaf membership/permutation,
  checked reduction, Ready preview and final tree witness, including successful
  final replacement for a partial exit. Storage-to-tree framing, ordering and
  cache invariants, Fenwick consistency, custody and demand/price evolution
  outside the selected service suffix remain separate obligations.

## Focused check

```sh
python3 -IB formal/solidcore/inv09/WriterHistory/check.py \
  --solc /path/to/solc-0.8.39 \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --imports /tmp/inv09-service-checked.hYwKb0
```

Supply the checked current INV-09 import directory. If there is no
`ServiceCompletion.olean`, the checker generates `ServiceSource` and compiles
`ServiceCompletion.lean` against the checked `Completion.olean` and its
dependencies in scratch.
