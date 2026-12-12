# INV-20 · Closing observation

> **Historical.** The proof in this directory is historical evidence for the pre-#1905 schedule, where a native child fork had to wait until after close; it proves the earlier catalogue text. [Current](Current/README.md) proves the current INV-20 text on main `4e35331bcc`.

The [clause at `7c5ca6df32`](../../../docs/reference/invariants.html#inv-20) required
closing eligibility to use the fixed close instant. A reachable child fork
occurs after close and cannot cancel the sale solely by preceding delayed
finalization. A funded final-day observation can qualify after its ordinary
price validity window expires.

## Source correspondence

- The coordinator prepares the deterministic native child with the same
  parent recorded by Zoltar. The adapter stores that parent's
  recapitalization deadline as its immutable close. For a deployed child,
  the parent has already forked. The schedule adds eight weeks for choice
  and one week for recapitalization. A successful native child fork records
  the current block timestamp and requires it to be at least one further
  week after close. Equality at that earliest time is allowed by the timing
  guard, and the recorded time is still strictly after close.
- `finalizeBranch` and `ensureReady` reach the stored adapter through the
  same coordinator path. The coordinator settles the auction before setting
  readiness. For an opened adapter, an authorized first finalization
  requires `block.timestamp >= closesAt`. An unopened adapter uses the
  separate empty finalization path. The engine receives zero capacity and
  a zero floor when closing is ineligible. Otherwise it receives the
  opened target and computes clearing subject to the floor derived from the
  canonical conservative price. Eligibility can still yield zero fill.
- The canonical feed is the factory's get-or-create entry for the security
  pool and child. OpenOracle stores the last report timestamp in seconds,
  updating it upon dispute. The feed sets the matching settlement period
  and requests full storage. OpenOracle can settle at equality with the
  final report timestamp plus that period. It stores the actual settlement
  time separately. The authenticated callback and recovery of a stored
  settlement both go through the same feed completion logic. The feed's
  observation time is **final report timestamp plus the challenge period**.
  Thus observation time is at most OpenOracle settlement time, which is at
  most feed completion time. Deferred callbacks can make these times differ.
- Through the pool's reporting gate, a started, unready branch permits
  acceptance only while its native fork time is zero and the block
  timestamp is strictly below close. After the gate closes, a callback or
  recovery can record a rejected candidate. The canonical observation stays
  in place. A successful canonical write updates
  the observation timestamp, raw price, and both funding limits together.
  The selected timestamp is the maximum among the initial timestamp and
  the observations that pass the completion gates, in transaction order.
  Older observations cannot replace it. A qualifying equal-time
  candidate may run sponsor operations while leaving the first tuple at
  that timestamp intact. The close reads the live canonical slot. The
  reporting gate freezes that slot through delayed finalization, including
  recovery attempts for reports whose eligibility time preceded close.
- The adapter reads the current collateral exposure, which is the maximum
  of capital commitment, the branch repair commitment and demand. With
  the stored auction present, branch repair commitment is chosen
  commitment plus target lots times lot size. The REP test is against
  the immutable auction inventory. Both funding comparisons include
  equality. Closing also requires an observation timestamp greater than
  zero, at most close, and at most one day behind close. The lower edge
  `close - 1 day` qualifies, while one second earlier fails. The raw
  adapter predicate allows an observation exactly at close, but canonical
  completion must happen strictly before close and cannot install such an
  observation. The fork test excludes a nonzero fork exactly at close,
  which the native schedule makes unreachable. The ordinary expiry is
  ignored by the closing predicate, including equality with close or the
  finalization timestamp. It is still enforced strictly at feed completion.

## Checked scope and assumptions

The binder pins the Solidity tree to `7c5ca6df326927b85d51dfdb025da728bef215b7`
and runs native solc 0.8.35 for typed body ranges. It checks ordered source
anchors in those ranges and extracts the schedule and scaling constants.
Its compilation input normalizes line endings and adjusts the imported
oracle's exact pragma for the unified compiler invocation. The emitted
Lean definitions are a manually reviewed projection, with kernel-checked
theorems over that projection.

The trace starts from the zero observation or an already admitted tuple.
It models completed attempts in transaction order, with canonical
deployment wiring, distinct non-genesis child identity, matching parent
IDs, and nondecreasing block time. The observation and settlement timing
relations assume authentic OpenOracle state and timestamps representable
as `uint48`. Arithmetic is over natural numbers on successful, in-range
Solidity paths. The guarded close subtraction is exact because the funded
quote first requires `observation <= close`. Each completion carries the
configured challenge period and ordinary validity duration for that feed
and chain. `passesOtherChecks` represents the remaining report guards,
including escrow authenticity, pending status, report count, profitability,
REP funding, positive liquidation price, the base-fee ceiling and successful
execution of the canonical write with atomic rollback on revert. The
strictly newer test already excludes the older-report rejection from the
canonical-write path.

The composed closing theorem compares the first eligible close with a
delayed first close for the same opened, unactivated auction. It uses
fixed chosen commitment, lot size, target lots and inventory, zero
pre-activation demand, and actual imported commitment bounded by chosen
commitment at both reads. These are explicit state premises. Choice ends
before the branch starts, the child begins in import mode, opening fixes lot
size and target, and import finishes only after auction settlement. Under
those premises the auction's reserved commitment determines the exposure
at both reads. The proof does not exhaustively verify capital ledger state
reachability or external token behavior. Its result is equality of the
engine's maximum-lots request and the raw price used to derive its floor,
with fixed feed uncertainty, lot/grid settings and successful floor
arithmetic. These fixed inputs give the same grid-rounded floor.
`submitBid` closes bidding at the deadline. Before finalization, an early
`refundBid` sets the settlement flag and pays the refund. The bid tree,
lot counts, and bid prices stay fixed. `previewFinalization` reads those
fields and the cap and floor to select the funded prefix and marginal bid.
It does not read the settlement flag. Thus the same request preserves
the clearing result, including a zero fill when no bid qualifies.

## Replay

From the repository root, use Lean 4.36.0 and native solc 0.8.35.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc-0.8.35 bash formal/solidcore/inv20/replay.sh
```

The replay builds the new projection in temporary storage and checks all
exported proof results listed in its axiom audit. No other invariant proof
is imported or replayed. The existing fixtures exercise expired and
previous-day observations, delayed closing after a child fork, the
preparation reporting cutoff, equal-time report handling and recovery.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'week-old opening quote|final-day|later native fork|fixed preparation window freezes|natively forked before activation|equal-time rival settlements|recovery retries fresh callbacks and retires stale ones' \
  solidity/ts/tests/statoblast/securityPoolCollateralRepairAuction.test.ts \
  solidity/ts/tests/statoblast/securityPoolPreparationPrice.test.ts \
  solidity/ts/tests/statoblast/securityPoolReportOperations.test.ts
```
