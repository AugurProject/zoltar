# INV-67 maturity cohort accounting

`Run.prefix_delta` proves that the modular difference between the inclusive
maturity prefix at `timestamp - 1` and the saved finalized prefix is the
natural sum of the newly mature questions’ scaled weights, provided that sum
fits a uint256. `Run.cohort_distinct` establishes distinct question IDs even
when several rows have the same deadline. A row contributes if its deadline
is positive, strictly above the previous routing cutoff and strictly below
the new timestamp, with no explicit frozen ID.

`Run.accounted` derives two invariants from an opening with unscheduled
positions and an empty index. Every inclusive prefix agrees modulo 2²⁵⁶
with the indexed row weights at or below its key, and the saved word agrees
with the prefix at the last appended routing cutoff (zero initially).
A live writer replaces one row under the same ID. Removing its old deadline
contribution and adding the new one preserves both invariants because
neither contribution lands at or below the consumed cutoff. Explicit
finalization removes the old contribution. A pooled freeze keeps the index
unchanged and retains the old indexed snapshots. When the modular delta is
zero it saves the newly read prefix without appending a routing cutoff.
In that case the saved word already equals the new read. No no-wrap premise
is needed for either cumulative prefix.

`Writer.step` supplies the modeled writer transition from successful
INV-42 index calls. It uses `Inv42.step` and the published modeled prefix
read for each actual call. The three cases are explicit removal, the
coalesced same-deadline difference, and removal followed by insertion at a
different deadline. Key zero makes no contribution.

`Projection.selects` constructs [PooledRun’s checkpoint premise](../PooledRun/Accounting.lean)
using the projected active book. It partitions the questions by the
checkpoint’s routing predicate and derives the cohort weight bound from
the well-formed book’s uint256 active weight. A positive reservation,
the minimum-finality guard and the clock bounds remain call premises.

## Projection boundary

The model covers one book and a fixed set of tracked IDs, including
unscheduled placeholders for IDs first used later. Project every writer
change to an indexed position, including changes in units at an unchanged
deadline. The initial index and saved prefix are zero. At each live writer
step, require that a positive old deadline is above the last appended
cutoff and that any positive new live deadline is also above it. The
modeled freeze steps correspond to calls that reach the prefix read and
use nondecreasing cutoffs. The guards are premises of the schedule history.
Frozen writer calls can be omitted from this history when they leave the
index and active projection intact. Rows below a pooled cutoff record
historical indexed weights, independent of later changes to frozen claims.

To instantiate the writer bridge, project the concrete index calls to
successful `runPublic` returns with the INV-42 root model and zero
sentinel. At the final checkpoint, match the saved word and index read,
stored deadlines and explicit frozen-ID status to the projection. Match
the checkpoint’s `previousCutoff` to the last cutoff appended to frozen
history (zero initially). In the example, the zero-delta read at key 4
leaves this cutoff at 3. For a call reaching the prefix read, take the
inclusive query key as the concrete `uint48 securityPoolTimestamp` minus
one. Thus the maximum uint48 key has no corresponding call timestamp.
Match the active rows to the book’s complete post-accrual question list,
including positions with zero actor holdings. The indexed units of the
scheduled active rows must agree with the materialized units. This replay
checks the modular accounting and the PooledRun interface. It leaves
Solidity storage refinement, fee materialization, reachability of the
writer and freeze guards, and funding of concrete releases to the caller.
It does not model forks or sealed books.

## Focused replay

Use the built SolidCore checkout documented by [INV-42](../../inv42/README.md),
Lean 4.36.0 and native Solidity 0.8.39.

```sh
SC=/path/to/solidcore LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 \
  bash formal/solidcore/inv67/Cohort/check.sh
```

The checker pins the settlement source inputs at `f244fadbfe`, checks the
published INV-42 map inputs, and reuses the PooledRun source binders and
arithmetic dependencies. It compiles into scratch space and audits the
exported theorem axioms, including INV-42’s inherited native reduction
trust for the writer bridge. Under Lean 4.36 that trust appears as
`bv_decide` certificate axioms owned by `MaturitySplit.extractTwoSlots`
instead of `Lean.ofReduceBool` and `Lean.trustCompiler`. The writer
theorems must use certificates from exactly that owner, and the other
theorems must use none. The example exercises a reschedule, explicit
removal, a zero-delta freeze, the strict deadline boundary, and two
distinct questions with a shared deadline across a prefix wrap.
