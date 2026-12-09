# INV-29 recovery trace

This package extends [INV-29](../Inv29.lean) at main
`4e35331bcc` and consumes
[INV-28 ObservationWrites](../../inv28/ObservationWrites/README.md). It checks
the literal [catalogue entry](../../../../docs/reference/invariants.html#inv-29).

| Catalogue clause | Lean result |
| --- | --- |
| Recovery of a deferred report uses its original settlement time. | `committed_entry` and `stored_operands` bind the ID, callback envelope and completion inputs to the same registered candidate and final stored game. `callback_uses_settlement_clock` and `recovery_uses_monotone_clock` bind the entry clock to the saved marker. `delayed_saved_clock` preserves both oracle clocks. The freshness anchor is the stored final report timestamp plus the challenge period. The stored actual settlement timestamp gates recovery and is emitted by `PendingReportRecovered`. |
| Running recovery later cannot buy another validity window. | `at_or_after_expiry` rules out acceptance for all entries at the original deadline and later. `settlement_callback_at_expiry` and `recovery_after_settlement_at_expiry` cover settlement exactly at the deadline, including recovery after intervening INV-29 actions. `accepted_tail` and `accepted_expiry` give the equal-time storage frame or the newer feed expiry and checkpoint deadline. `rejected_expiry` preserves the current feed expiry, including when a rejection can dispatch against a separately fresh canonical price. |
| An upstream settlement and a terminal local result are distinct states. | `settlementTransition` projects the oracle write and its nested callback together. `inner_revert_keeps_settlement` retains the saved marker and the prior local state. `outer_revert_restores_both` restores the pre-settlement projection. `above_cap` distinguishes a returning deferred callback from a reverting recovery. |
| Once terminal, the report cannot run the local batch a second time. | `before_consumers` places the active lock and per-ID terminal writer before the canonical checkpoint and operation dispatch. `committed_projection` derives the INV-29 outcome, canonical clock and batch count from the ordered trace. `no_second_completion` and `terminal_suffix` freeze the outcome and batch count after completion. `kept_settlement_recovery_single_batch` bounds the count across recovery of a kept settlement after callback rollback and any subsequent suffix, including the rejected canonical-fallback branch. |

## Source correspondence and execution premises

- Use the canonical deployed feed, its immutable oracle and challenge
  period, and the per-ID escrow created and started by a committed request.
  The checked oracle ID increment supplies a fresh ID. The feed requests
  timestamp mode, dispute tracking and full game storage, and its report
  record binds that ID to the escrow, sponsor and fee ceiling. The batch
  belongs to that same ID. The latest wrapper samples the current
  `pendingReportId`; ID-specific recovery can address an older pending
  candidate.
- Use ordinary Solidity ABI and storage semantics for the pinned code.
  An oracle settlement or dispute preimage represents the actual game for
  that oracle and ID after the hash check, with no different game/helper
  preimage accepted for that commitment. Start settlement from an eligible,
  previously unsettled game with a nonzero final report timestamp and a
  nonzero actual settlement block timestamp fitting uint48. The oracle
  stores the final amount pair, report timestamp, count and newly written
  settlement marker before the callback. Its authenticated settlement and
  dispute writers refuse a settled game. The tracked uint24 count and
  uint128 amounts are the typed source values.
- For callback entry, use the actual oracle-to-escrow call and the actual
  escrow-to-feed call, with the caller addresses, report ID and final pair
  forwarded by those two hops. The escrow ignores the callback time
  argument. For recovery, use the registered candidate and the typed
  `storedGame` reads for that ID, with a nonzero marker. Both read the same
  final report clock during validation. No stateful call intervenes between
  candidate load and the pending/processing guards. The model's callback
  settlement premise comes from the upstream write, since the feed callback
  path has no independent settlement-marker check. The oracle timestamp-mode
  marker is the callback block's `block.timestamp` because both calls
  execute in the same transaction. On the canonical chain, a recovery that
  observes the marker runs in that block or a descendant block, whose
  timestamp is at least the saved timestamp. These execution premises
  supply `entryClock`; the recovery contract checks only marker nonzeroness.
- `Reads` supplies the actual block timestamp and base fee, current
  processing flag, reporting-window predicate, profitability, REP budget,
  liquidation-price predicate, computed price and whether the attached
  batch is nonempty. The economic input is the profitability predicate,
  with the zero-report check handled separately. External view reads use
  their source-time inputs and return normally on a committing path.
  Preserve the source branch order and the three distinct fallback reason
  hashes. The chain ID and feed challenge period stay fixed across compared
  attempts, and a delayed attempt has a nondecreasing block timestamp.
  The strict freshness check uses the current block timestamp and a window
  of challenge period plus chain-specific slack.
- Naturals represent checked arithmetic and exact casts on successful
  paths. In particular the newer accepted branch inherits INV-28's
  subtraction, product and epoch checks and uint48 expiry bound.
  The projected getter includes the zero-clock case. A successful
  canonical checkpoint calls the universe's capital ledger `acceptPrice`
  directly with the exact deadline, the new epoch and the feed's immutable
  uncertainty (`accepted_expiry` records all four arguments). The ledger's
  `onlyPriceFeed` modifier admits only its pool's canonical feed. The ledger
  checkpoints accounting and delegates with that unchanged deadline. The lifecycle delegate writes it to the ledger's
  `priceValidUntil` in the ledger storage context. These downstream
  statements describe the successful call path and its writer, without
  modeling subsequent ledger state changes.
- A dispatch event records entry to the feed helper, which immediately
  returns for an empty batch. The count measures committed processing of
  a nonempty batch. Per-operation success, gas, transfer effects and keeper
  liveness are outside the projection. A nested completion observes the
  active lock and terminal result before either consumer. A failed
  operation call can roll back on its own. If the enclosing completion
  fails, its terminal write and operation effects roll back together.
  A failed local callback can leave the upstream settlement committed if
  the outer oracle call succeeds, including its post-callback gas check.
  The low-level call's status is discarded. The outer and inner retention
  flags model the two frame outcomes in `settlementTransition`.
  On callback, `innerKept` covers the escrow’s full return to OpenOracle.
  A revert during the escrow’s `reportOutcome` read or `ReportCompleted`
  emission also rolls back the preceding feed writes and operation effects.
  On recovery, retention covers the full return of `recoverReport`, including
  its final `PendingReportRecovered` emission. A revert there restores the
  pre-recovery local state and leaves the earlier settlement marker intact. The
  transition exposes the committed INV-29 state and the local result.
  An outer revert discards the local result even if the callback returned
  successfully. Deferral is a returning callback with no terminal write.

The replay checks pinned inputs and named source sites. It generates the
INV-28 slot map, accepted-write sequence and window from compiler data and
reuses that module in the recovery projection. The recovery-route,
authentication and rollback correspondence relies on the execution premises
above. Lean checks the transition abstraction and its composition with
INV-28 and INV-29. It does not interpret EVM bytecode or derive those
premises from a deployed instance.

## Focused replay

Use Python 3.9 or later, Lean 4.36.0 and native solc 0.8.39. Run from the
repository root.

```sh
python3 -IB formal/solidcore/inv29/RecoveryTrace/replay.py \
  --lean /path/to/lean --solc /path/to/solc
```

The replay uses a temporary Lean build, makes warnings fatal and audits each
public recovery theorem's axiom dependencies. It needs no dependency
installation, Git history, network or historical test suites. As in INV-28,
solc extracts the AST and storage layout with the imported oracle's exact
pragmas adjusted only in compiler input memory.
