# INV-20 child history at 62fe9e7f1b

`child_close` compares the first adapter finalization read with the same
opened auction at its fixed close. It derives the selected quote, its
strictly pre-close timestamp, the final-day eligibility test and equality
of the engine's cap and grid-rounded floor. `child_exposure` gives the
exact collateral exposure `chosen + lots * lot`. `post_close_no_attempts`
also shows that all five INV-28 canonical words, including the epoch,
frame across the post-close segment.

| Projection | Solidity source |
| --- | --- |
| `Capital.fresh`, `CapitalStep.choose` | `SecurityPool.prepareForkChild` creates the ledger and starts imports. `SecurityPoolForkCoordinator.choose` adds the exported position's commitment and imports that same position into the child ledger. The lifecycle delegate forwards its unmodified commitment and cohort to `importPosition`. |
| `Insert`, `Repair`, `Roots.total` | `SecurityPoolCommitmentIndex._create` writes the leaf and inserts it in active, current or next. `SecurityPoolCommitmentTree._insert` attaches a new leaf beside the old leaf or creates an empty cohort's root. `_repair` refreshes child sums and the two rotations reattach and refresh both affected nodes. `totals` adds the three root commitments. Retirement reservation updates track separate fields. |
| Pre-activation capital steps | `synchronizeDemand` only reduces demand. `setDemand` and `recordSettlementRepair` require open capital. Index membership mutations require sealed imports, accounting checkpoints return during imports, and `acceptPrice` skips index health calls during imports. Proportional fee credit requires zero eligible commitment while imports are open. Freeze snapshots, bid registration, custody and auction opening do not change the three projected capital fields. `_settleBranchRepairAuction` installs the auction cohort after the adapter returns. `_finalize` then finishes import and activates the child. |
| `reportStep`, `report_history` | The authenticated callback and recovery routes enter the shared feed completion. INV-29 supplies committed terminal events, rollback and deferral. INV-28 replays consumer events into the same storage given to the next completion. The validation reads use the stored final timestamp and amounts, the feed's configuration, and the coordinator's started, native-fork and cutoff gate. |
| `child_close` | The coordinator finds the same child's adapter and the adapter reads the pool's canonical feed and native child slot. `oracleExposure` reads indexed commitment, auction exposure and demand. `finalize` tests funding at `closesAt` and submits the cap and floor or two zeros. |

The capital trace contains a structural insertion witness, not a supplied
change in indexed totals. The increment and rotation frame follow from
addition over each tree. Demand zero follows from default initialization
and the synchronization bound. The report trace derives the ClosingRead
list from accepted committed events. Price is computed as
`amount2 * PRICE_PRECISION / amount1`, the funded limits are computed by
INV-28, and the observation and expiry arithmetic use the shared
challenge and chain-specific window. Equal-time acceptances enter the
list but leave the first canonical tuple in place. The real cutoff
excludes any accepted committed entry in the post-close segment.

## Remaining correspondence premises

- The caller supplies the execution projection for one non-genesis child.
  Its pool, universe, parent-fork timestamp, ledger/delegate storage,
  index, feed and auction must refer to the deployed canonical contracts.
  In particular, the feed read by the adapter is the very feed whose
  storage words enter the report replay. `History child` shares a key and
  configuration across both segments. It does not resolve deployed
  addresses or storage slots from EVM state.
- A successful choice maps to the actual imported cohort, one leaf at the
  actual insertion path, and the actual sequence of path refreshes and
  rotations. The initial storage is fresh. Each non-choice committed
  operation must match one of the source-mapped pre-activation paths.
  Imports remain open through the adapter read, and cohort installation
  and finished imports are outside this prefix. The replay checks source
  anchors for these guards but does not execute the AVL implementation
  or prove transaction-dispatch coverage.
- Each report call supplies the candidate and stored game for its own
  report ID, the authorized route and actual validation inputs, and
  whether the enclosing execution kept the local writes. The saved
  seconds-mode settlement must satisfy
  `reportedAt + challenge ≤ settledAt`, from the upstream settlement
  guard. INV-29 derives `settledAt ≤ completion time` for admitted entries.
  Candidate/outcome bookkeeping, authenticity of the underlying storage
  reads, fee, profitability, REP budget and positive liquidation price
  are source-to-model inputs. The canonical-word replay is threaded.
  The other bookkeeping fields are supplied per call.
- Segment the calls in execution order at the fixed close, with the
  second segment ending at the first adapter read. Use the actual
  started flag and native slot per call. The native prefix includes
  only the one native write if it committed before the adapter read,
  including transaction order within the read's block. Its guard is the
  native response schedule for the recorded parent. The two endpoints
  refer to the same successfully opened adapter and fixed auction
  parameters. Successful reads and checked arithmetic must be defined
  on the executed branch, including positive price denominators and grid
  and representable casts and products where Solidity requires them.

These premises concern execution identity, ordering, guards and arithmetic
definedness. The indexed sum, demand, exposure, quote tuple and engine
argument equalities are theorem conclusions. The result is about the
engine arguments and the fork gate. Bid clearing, transfers and successful
completion of the enclosing finalization remain outside this projection.

## Focused replay

Run from the checkout with Python 3.9+, Lean 4.36.0 and native solc 0.8.35.

```sh
python3 -IB formal/solidcore/inv20/ChildHistory/replay.py \
  --lean /path/to/lean --solc /path/to/solc-0.8.35
```

Replay verifies pinned inputs, runs the published compiler binders and
the added capital anchors, builds the imported Lean modules in temporary
storage, checks the new theorem axiom reports, and compiles the examples.
The examples cover insertion with rotation, zero demand, deferral and
rollback, delayed recovery, equal-time first-write retention, and a
strictly newer report at the exact cutoff. The focused replay has no
dependency on Git objects, a SolidCore checkout or historical suites.
