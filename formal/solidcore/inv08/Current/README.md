# INV-08 for the current single-asset fee stream

The [catalogue](../../../../docs/reference/invariants.html#inv-08) fixes the funded streams
and eligibility over the interval. From a reachable checkpoint state,
`subdivisionsAgree` gives equal cumulative collateral release for any two
finite, nondecreasing checkpoint schedules with the same endpoints.
`run_reachable` proves that every advancing checkpoint satisfies the
checked release bounds and that the final state is reachable.
`retainedRemainder` identifies the exact modulus left in the integral cursor
after a release. `fullVesting` gives lifetime releases equal to every recorded
deposit and zero outstanding at or after the last stored expiry.

## Source correspondence and proof boundary

`bind_source.py` checks the exact Solidity bytes of the fee-stream contract and
its import closure, then compiles those bytes with solc 0.8.35 and checks the ABI
and storage layout. The [Lean proof](Inv08Current.lean) works over a handwritten
projection of those source bodies. The compiler checks the concrete source
identity and projection layout. Lean checks the projected transitions and their
arithmetic. The source-to-projection correspondence is a manual review boundary.

| Current Solidity body | Lean projection |
| --- | --- |
| `initialize(uint48)`, lines 32–38 | `genesis` sets the positive duration and uses the deployment call's block timestamp. The fresh clone provides zero cursors and a zero expiry sentinel. |
| `addStream(uint256)`, lines 43–54 | `addStream` reads the last cumulative record, writes the same ID at equal expiry or the next ID otherwise, and adds amount × funding time to the cursor. `funding_represents` links each record to all deposits through its ID, including multiple deposits into the same second. |
| `_expired`, lines 100–111 | `expirySearch` has the two early exits and the upper-midpoint loop. `selected_eq_search` connects it to the 48-step search and `expiryBoundary` characterizes all funded IDs on either side of the result. `midpointFits` covers the guarded uint48 midpoint calculation. |
| `_integral` and `_preview`, lines 78–98 | `numerator_eq` gives the sum of each deposit's amount × min(quote time, expiry). `preview_total` subtracts the funding baseline and accounts for previously paid whole units. |
| `release` and `checkpoint`, lines 57–71 | `release` advances the cursor by payout × duration, decrements outstanding and records the settled expiry. `checkpoint` uses that transition only when wall time advances. Equal-time checkpoints in a subdivision return zero. |

The initial call assumes a fresh authenticated clone with a valid authority
and exactly one deployer initialization, as in
[SecurityPoolCapitalFeeStreamsDeployer.create](../../../../solidity/contracts/statoblast/SecurityPoolModuleDeployers.sol#L52).
`Reachable` describes successful authorized funding and release calls. It
carries the funding cap, timestamp and expiry fit conditions. Each record ID
is at most its end timestamp, which gives the expiry-ID bound on funding.
`checkedReleaseBounds` proves that forward uint48 quotes and releases have
ordered rate subtraction, sufficient outstanding, and integral and cursor
updates below the uint256 limit. The proof uses the logical Solidity mapping
and standard zero initialization. Clone bytecode and authority decoding, gas,
compiler correctness, rejected calls, transfer or ledger eligibility accounting,
and reinitialization by the deployer are outside the projection.

The replay compiles the source-only lemmas in `Inv08Schedule`, `Inv08Prefix`
and `Inv08Expired` with the current proof. The search boundary proof adapts the
arithmetic from `Inv08SearchBoundary`. These dependencies are independent of
the earlier contract model.

## Replay

Use Python 3, native solc 0.8.35, Lean 4.36.0 and the built Mathlib dependencies
in a checkout of the SolidCore revision pinned by the repository.

```bash
LEAN=/path/to/lean SOLC_035=/path/to/solc-0.8.35 SOLIDCORE=/path/to/solidity-lean \
  bash formal/solidcore/inv08/Current/replay.sh
```

Replay checks the source, ABI and layout, then compiles the Lean proof with
warnings treated as errors and checks the exported theorem dependencies against
the standard Lean axiom allowlist. It uses a temporary directory outside the
repository.

The compiled regression and reference-model fuzz checks are:

```bash
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  solidity/ts/tests/statoblast/securityPoolCapitalFeeStreams.test.ts \
  solidity/ts/tests/auditCapitalIndexFuzz.test.ts
```

The ledger integration check targets passive preview, pre-expiry entitlement
and allocation before a new deposit:

```bash
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'read-only checkpoint|prepaid purchase rewards|new deposits do not capture old earnings' \
  solidity/ts/tests/statoblast/securityPoolLinearFees.test.ts
```
