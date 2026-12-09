# INV-10 cohort clock on the represented path

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator.

`detach_correspondence` derives the final report, including its restart and
timestamp table, and the cohort's touched clock from a single batch-zero
tree history. The claim uses the same root and path as that history's final
detach. The cohort clock from `canonicalCohort` is a conclusion here, which
supplies the correspondence premise of TreeClock's standalone claim theorem.

- [Suffix.lean](Suffix.lean) lowers the healthy suffix loop to subtree
  overwrites, the maximum-price early return, and the two boundary descents.
  `suffix_row` proves that an observation replaces the effective path stamp
  of a covered row with the new epoch and preserves the stamp of an adverse
  row. Coverage includes a leaf at exactly the liquidation price and a lazy
  tag on an ancestor. The epoch bound is needed only for the row of interest.
- [Trace.lean](Trace.lean) starts at the cohort's batch-zero import at epoch
  zero. Valid sealing performs the epoch-one suffix write. At exact expiry or
  later, sealing keeps the tree and index report unchanged. Each operating
  acceptance appends a report and updates that same root. Insertions, pushes,
  deletions, rekeys, and writes to other leaves frame the cohort. A prior
  partial claim can take the cohort's row out and reinsert it at the same
  key, with the stamp materialized by its touch. TreeClock supplies insertion,
  detach, and rotation preservation. `replay_rows` derives the cohort's stamp
  bound at each acceptance. `detach_read` equates the represented path read
  with the stamp returned by detach, and `detach_correspondence` identifies
  that returned row by the installed cohort ID. The initial mutation epoch and
  other cohort clock fields are zero throughout this projection, so the path
  stamp is also the effective epoch.
- [ClaimHistory.lean](ClaimHistory.lean) passes the concrete detached row and
  final report to CommittedClaim. `standalone_from_trace` derives the first
  adverse observation inherited by a standalone winner. `merge_from_trace`
  uses the same source detach and the actual receiver path after source
  rekeying in batch zero. It checks the receiver stamp readback and effective
  merge clock through TreeClock's committed merge theorem. The source removal
  can leave no cohort row when the final lot is claimed. Existing TreeClock
  lemmas cover receiver framing in a distinct batch and reinsertion at an
  explicitly supplied destination root.
- [Examples.lean](Examples.lean) checks a lazy upper-subtree write at
  threshold equality, an equal-price row across the subtree boundary, valid
  and exact-expiry seal, right descent and the above-maximum early return.
  An expired-seal trace accepts adverse, equal-health and same-price adverse
  reports, removes a sibling so the cohort moves to the root, and includes a
  partial claim followed by a final detach. It checks the standalone claim,
  the selected adverse epoch, display start, and elapsed time.

## Source coverage and remaining premises

The replay pins the source bytes and checks ordered clauses within Solc AST
function bodies. In addition to the inherited activation, claim, and tree
bindings, it checks `importPosition` and `_create`, `finishForkImport`,
`acceptPrice` and its expiry restart, `observeHealthy` and the actual suffix
branches, `healthEpoch`, `_touch`, `_push`, and the clock read in
`moveRepairAuctionShare`. The ordinary edit bindings cover `claim`,
`replace`, `split`, `transferTo`, `requestRetirement`, and `retire`
at the relevant clock and tree operations. For multi-leaf changes the trace
composes leaf edits, including detach without immediate reinsertion and later
insertion into batch zero. Edits wholly in another batch leave the projected
root unchanged. The coordinator activation chain uses parsed AST because its
transitive imports require another compiler version.

The correspondence is conditional on a successful source projection. A
represented root uses the actual batch-zero membership, correct child and
parent links, position-to-node identity, fresh branches, correct cached
minimum and maximum prices and heights, and sorted prices at seal and each
acceptance. The final root has unique rows by position ID, and the supplied
path must be the one selected by the source position link. Lean derives the
stamp on that path. The source projection supplies structural validity and
identity. The proof does not establish their preservation from all Solidity
calls.

The trace covers the live fixed-threshold cohort through the final touch.
A prior cohort edit must be a partial draw that leaves its key, batch and
non-observation clock fields intact. Any other operation that changes those
fields or removes the cohort would need a different history model. Proving
that all reachable public calls admit this restricted trace, including
authorization and exclusion of other cohort mutations, remains substantial.
The import projection starts before any index observation and supplies the
zero defaults of the installed position. Report acceptance and its timestamp
and previous deadline come from the ledger projection. Chronological order
is needed for the standalone consequence. Claim capital, bidder settlement,
cache validity at claim time, retirement decisions, checked arithmetic and
successful call semantics remain the existing external inputs. This includes
the ledger cache and deadline used by the merge clear guard. Fees, arbitrary
batch routing, EVM rollback and bytecode refinement are outside this model.

## Focused replay

```sh
python3 -IB formal/solidcore/inv10/CohortClock/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

Replay verifies dependencies against the baseline, rebuilds only the imported
proof modules and this directory's modules in an isolated temporary directory,
and checks the regression examples with the Lean kernel. It audits all local
named theorem reports and admits only `propext`, `Quot.sound`, and
`Classical.choice`. It uses no historical suites or shared proof cache.
