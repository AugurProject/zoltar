# INV-11 cash allocation at `521ff4b25d`

## Writer census

[writers.txt](writers.txt) lists every coordinator function, its direct
allocational assignments, and its internal call edges. Replay enumerates them
from the pinned solc AST, including writes through struct-member aliases and
assignments to entire mapping entries. The coordinator has no base contract,
assembly or delegate execution. The only modifier on the writer and start
entry points is the shared lock. The following source analysis accounts for
the resulting effects.

| Function | Effect on frozen cash and commitment, chosen commitment and gross cash |
| --- | --- |
| Coordinator constructor, `activateOrigin`, `nonReentrant` | Initialize or write clocks and lock state. The tracked mappings start at Solidity defaults. |
| `_freeze` | The frozen shortcut writes nothing. Otherwise the settlement return supplies `fork.cash`, the capital getter supplies `fork.commitment`, and the final flag prevents rewriting either. |
| `freeze`, `prepareBranch`, `prepareSourceMigration`, `startBranch`, `recoverUnchosenCash` | Can write the source snapshot through `_freeze`. Their remaining paths have the effects below. |
| `choose` | Calls `_freeze`; adds the exported commitment to the prepared child row and overwrites that row's gross `parentCash`. Backing, assigned cash, the choice marker, child import and log are separate effects in the same call frame. |
| `_prepare` | Writes the child clock, preparation metadata and fixed root. Its initialization leaves the allocation fields at their mapping defaults; the prepared shortcut returns the same key and preserves them. |
| `ensureReady` | An unprepared non-origin child may cause `_freeze` and `_prepare`; the equality check binds the returned child to the requested native key. It then uses `_finalize`. |
| `_start`, `_prepareSourceMigration`, `_createBranchRepairAuctionIfNeeded` | Write started, migration or auction metadata. The REP migration loop can deploy or mint native child REP. Each iteration and its token calls frame the coordinator's allocation fields. |
| `finalizeBranch`, `_finalize`, `_settleBranchRepairAuction`, `_initializeChildSettlement` | Read gross cash for funding, with possible auction proceeds added separately. Readiness, clock and external settlement/custody writes preserve the coordinator's gross amount. |
| `_recoveryQuestion`, `_recordRecovery` | Set or spend the separate neutral cash basket and track recovered shares and units. Source gross cash and frozen commitment are read-only here. |
| Explicit coordinator views and generated getters | Read only. |
| Capital ledger `freeze` | After `_checkpointAccounting`, snapshots REP and commitment with `commitmentIndex.totals()`, then sets the capital frozen flag. The capital state and the lifecycle and repair auction delegates have no other direct writers to that commitment word or flag. |
| Capital ledger `synchronizeDemand` | Writes demand. The later getter in coordinator `_freeze` still reads the commitment snapshot. |
| `sealUniverse`, book `sealForFork`, settlement `_collectFees` | Seal the registered book at fork security-pool time after protecting matured claims. The first return of book `totals` is live cash. That exact value supplies `demandAttoEth` and the seal's cash return. Fee collection uses the separate fee escrow. |
| Settlement `createChildUniverse`, `withdrawForkRecoveryCash` | Debit settlement availability. Availability is initialized from the seal cash but lives in a separate contract and field. These debits preserve coordinator `fork.cash`. |

Here `C` is the live book cash at the seal read, and `K` is the sum of
the active, current-retirement and next-retirement root commitments at the
capital snapshot. The root and book values are actual reads at those cuts.
The proof needs neither a reconstruction of matured claims nor a sum of
precomputed owner weights to obtain the denominator.

## Source execution and induction

The source-level model uses Solidity keyed storage. The child key is the
low 248 bits of Keccak-256 of `abi.encode(source, outcome)`.
`_prepare` takes this key on both of its paths. The pool uses the same
lookup to prepare custody, and `choose` uses that returned key for both
`branches[child]` and `capitalLedger(child)`. The source lookup for the
freeze and export is `capitalLedger(source)`. In the capital delegate,
`exportChoice` settles the sender, uses their remaining position ID to
read `accountOf`, and copies its live `position.commitment` into the
return. The coordinator uses that exact word for the cumulative addition
and the event, and passes the same position and sender to child import.
`remainingCommitment`, REP, retirement order and fee fields have distinct
roles. A completed import requires positive commitment and REP.

Projection proceeds by the dynamic call tree. Separate contract accounts
frame coordinator storage on external calls, and the coordinator lock
rejects callback entry to every path that reaches a tracked writer or
`_start`. The unlocked `activateOrigin` entry requires the configured security
pool as its caller and writes the origin clock’s ready flag. For a
successful coordinator call, take the snapshot effect when `_freeze`
returns and take the choice effect from that call's actual export and
import. Other statements frame the tracked state by the census. Calls
that revert can be erased at their frame boundary, including inline
freezes, successful subcalls, markers and logs subsequently rolled back
by an enclosing transaction. Success excludes checked arithmetic failure,
gross quotient overflow, import failure and failed tail effects. Time,
gas, backing and guard checks constrain which executions succeed.

At this pin there is one choice per coordinator `choose`, with no
coordinator batch-choice entry. When caller code iterates such calls in
one transaction, induction on the iterations uses `Execution.seq` in
order. A caught failed call contributes the identity and no export. If
the outer batch rolls back, `Execution.rollback` discards its entire
projection. The native migration loop is a loop over REP outcomes, whose
body has the empty allocation effect at every iteration.

[CashAllocation.lean](CashAllocation.lean) starts at deployment defaults.
`firstFreeze` and `frozenPersists` identify the first committed snapshot
and preserve it. `fromDeployment` derives the accumulated commitment for
each child key from the exports generated by the execution rules. No
caller-supplied journal alignment is required. At an on-key choice, the
stored commitment becomes its previous value plus that export, and the
stored cash becomes one floor on the new total. Off-key choices and
nonallocation writes preserve the row. At the first freeze of a source
there were no earlier successful exports from it. If the queried row has
no exports, its cash remains zero, including when it is first prepared or
started after the freeze.

`getterAllocation` identifies the two allocation fields in the
compiler-generated `branches(child)` getter at a committed cut.
`startAllocation` identifies the second operand of `BranchStarted` on
the emitting arm of `_start`, whether reached by `startBranch`,
`finalizeBranch` or `ensureReady`. The proof uses the empty-choice frame
of the start prefix after any inline freeze and preparation. The started
shortcut emits no event, and an event later rolled back is discarded.
On activation `_initializeChildSettlement` passes that same gross row
value as `parentContributionAttoEth` and passes repair proceeds
separately. The native fork time is written once for an installed universe,
and `getForkChoiceDeadline` adds a fixed offset. The strict upper bound
in `choose` and the inclusive lower bound in `_start` are disjoint.
After the emitting start, ordinary nondecreasing block timestamps and
the local source binding exclude later choice writes to that row. The
funding read therefore uses the same gross operand. Settlement combines these operands only when funding the child
book.

`grouping` and `groupedStart` prove a single division after summing group
subtotals. `reordering` and `reorderedStart` compare both read forms when
the actual selected exports are permuted at the same frozen inputs.
`requestReordering` expresses the version for permuted owner requests
when the read supplies the same commitment per request. For a pure
reordering from a common frozen ledger state, the export path preserves
live commitment values: `claim` pushes fee and health tags and clears the
settled fee balance, and a successful positive export keeps the live
position ID. `accountOf` reads the live leaf commitment. The marker is
owner-specific, and imports mutate the prepared child's separate ledger.
Thus other owners' successful choices alone do not change the weight
read by a later choice. This comparison fixes any intervening operation
that changes the effective live commitment or eligibility of a compared
owner. Success of both orderings is required.

## Premises and relation to published proofs

- Trusted Solidity semantics supply the account and keyed-field storage
  model, initial zeros, typed call and return transport, checked integer
  operations, static reads, call-frame isolation and rollback through
  outer transactions. The proof uses logical mapping keys. A packed-EVM
  instantiation separately needs physical storage-word separation and
  preservation of packed neighbors.
- Protocol wiring is the canonical pool, coordinator, Zoltar, capital
  ledgers and delegates, settlement and associated book. A common frozen
  snapshot refers to the same `C,K`, both executions must commit, and
  the literal property is for `K>0`. The proof does not infer a whole
  ledger state or matching exports from equality of just `C,K`.
  Request-level comparison of histories with other changes requires the
  same live commitment read per compared request, as stated by
  `requestReordering`.
- At a queried child key, committed choices contributing to the row must
  be from the queried source. For the funding interpretation, the
  prepared row and canonical child ledger must also belong to that
  source. For an outcome-specific read the prepared row and every committed
  export routed to its key must identify the queried source and outcome.
  Under this local condition, `outcomeGetter`, `outcomeStart`,
  `outcomeGrouping`, and `outcomeReordering` count commitments selected
  by source and outcome. A synthetic route assigning two outcomes of one
  source to one key demonstrates the distinction: the keyed total is
  seven, and only three units belong to the first outcome. These are local branch identity conditions. The
  `_prepare` shortcut checks only `prepared` at the key. Source-level
  mapping semantics alone do not give injectivity of the protocol's key
  function. The Lean proof counts by actual child key and does not
  assume global injectivity.
- The Lean kernel checks the transition induction and read equations.
  The connection from Solidity bodies to those transitions is the
  source-level argument above, supported by the pinned AST census and
  operand checks. This package does not give a new interpreter
  refinement for the external calls or establish their success.

[GrossExecution](../GrossExecution/README.md) supplies the checked
`occurrenceSuccess` arithmetic slice. Its starting aliases here are
`forks[source]` and `branches[child]`, and the local is the word
from `position.commitment`. Its previous commitment is the induction
state and its two fork operands are the first snapshot. The addition
fit, positive divisor and quotient fit follow at a successful cut.
Under the published compiled-model premises, the slice writes exactly
the `writeChoice` amount. Replay checks that the coordinator and
vendored floor body are byte-identical to the GrossExecution inputs.

[BranchStart](../BranchStart/README.md)'s `startOperand` identifies the
same event operand at a packed-storage cut under its physical framing
premises. Here the no-choice frame follows from the logical writer
census, including the lock on the external-call path. The coordinator
source is byte-identical to that proof's pin. The published full
`readback` theorem's matched occurrence list and StartCut are not used
to establish either the snapshot or the allocation induction.

## Scoped replay

Use Lean 4.36.0 and native solc 0.8.35 from the repository root.

```sh
python3 -IB formal/solidcore/inv11/CashAllocation/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

Replay reads pinned sources from Git, checks the AST writer census,
source operands and published slice identity, then kernel-checks Lean
with warnings as errors and checks each exact recursive axiom set in
[theorems.axioms](theorems.axioms). It runs no historical suite.
