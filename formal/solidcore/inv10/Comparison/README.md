# INV-10 same-bid vesting comparison

[Inv10Comparison.lean](Inv10Comparison.lean) proves that a merge which
starts fresh vesting for a healthy receiver vests no faster than a
standalone claim of the same bid. Both branches use the bid's positive
fill, the installed per-lot amounts, and the same claim-time oracle state.
The comparison uses equal principal and starts both branches with zero paid
penalty.

- The fork coordinator installs the finalized auction's cohort before sealing
  imports. During imports, accepted prices update the cache without recording
  an observation. At activation the index records a report at the activation
  timestamp if the cached price is still valid. Expiry equality records
  nothing. Each later accepted report advances the epoch, and a report at
  or below the cohort's threshold stamps it healthy. The history permits
  multiple epochs at one block timestamp.
- The standalone claim copies the cohort's clock and installed threshold.
  Positive fill and the installation grid make that threshold equal to the
  threshold recomputed on the bid's share. The receiver's threshold is
  computed from its settled balances plus that same share. The sum of the
  two separately floored backing amounts is at most the backing amount
  computed on the sum. Applying the second division with each live
  commitment shows that if both inputs are healthy, the merge is healthy.
  Thus a freshly distressed merge with a healthy receiver requires strictly
  distressed lots. Receiver equality qualifies as healthy. Lot equality
  rules out this branch.
- Induction over the cohort's recorded observations bounds the clock stamp
  and all recorded times. For distressed lots the standalone observation is
  the successor of the cohort's last healthy stamp, or epoch one if there
  was no healthy stamp. Its timestamp is at most the merge time. The merge
  uses the latest observation and starts elapsed time at the merge floor.
  The hour clamp and integer division preserve the elapsed-time ordering.

## Premises and scope

The claim-time inputs are a canonical activated cohort, a first positive
fill, and a settled live receiver whose effective stamp equals the latest
epoch and whose premerge balances meet the rounded health threshold at
that report. The premerge threshold inequality is the catalogue's
healthy-receiver premise. The proof does not derive it from the receiver's
epoch stamp alone. The code tests that stamp and the **combined** threshold
when choosing the fresh branch. A theorem for every execution of that
branch would additionally need a receiver reachability proof supplying the
premerge inequality. The cohort side derives its adverse observation and
time bound from the activation and report history.

The source correspondence uses the parent projection's live-leaf and
lazy-tag invariants, including preservation of the cohort clock as earlier
claims reduce the active cohort. The history is the full sequence through
the claim time, excluding import-time cache updates. At application time
the evaluation timestamp is at or after the claim and both clocks are
evaluated for the claim-time report. Subsequent clock changes, takeover
eligibility, and reward amounts on different principals are outside this
comparison.

## Replay

From the repository root, use native Solidity 0.8.39 and Lean 4.36.0.

```sh
python3 -IB formal/solidcore/inv10/Comparison/replay.py --solc /path/to/solc-0.8.39 --lean /path/to/lean
```

Replay checks the parent projection's typed source bindings and extracts
its constants. The additional activation and claim bindings use parsed AST
function bodies and byte-for-byte baseline matches. Parsing the coordinator
separately accommodates its transitive OpenOracle import pinned to Solidity
0.8.28. Lean checks the comparison and its boundary examples with warnings
as errors, then audits the four reported theorem axiom sets.
