# INV-08 for the current fee streams

The [catalogue](../../../../docs/reference/invariants.html#inv-08) fixes the funded streams
and eligibility over the interval. The contract keeps two schedules, purchase
fees and resolution fees, each with its own vesting duration, and releases both
through one shared time. From a reachable state of both schedules,
`pairSubdivisionsAgree` gives equal cumulative collateral release for any two
finite, nondecreasing checkpoint schedules with the same endpoints, and
`pairCheckpointFrequency` equates it with the direct quote. `pairCheckedReleaseBounds`
gives the checked release bounds of both schedules. `pairRetainedRemainder`
identifies the exact modulus left in each integral cursor after a release.
`pairFullVesting` gives lifetime releases equal to every recorded deposit of
either kind and zero outstanding at or after both schedules' last stored expiries.

## Source correspondence and proof boundary

`bind_source.py` checks the exact Solidity bytes of the fee-stream contract and
its import closure, then compiles those bytes with solc 0.8.39 and checks the ABI
and storage layout. The [Lean proof](Inv08Current.lean) works over a handwritten
projection of those source bodies. The compiler checks the concrete source
identity and projection layout. Lean checks the projected transitions and their
arithmetic. The source-to-projection correspondence is a manual review boundary.

A `State` is one `Schedule` storage struct together with `releasedThrough`. The
single-schedule theorems (`reachable_represents`, `run_reachable`,
`subdivisionsAgree`, `retainedRemainder`, `fullVesting`) are stated for it. A
`Pair` holds the purchase and resolution schedules, and `pair_components` shows
that each component of a reachable pair is a reachable single schedule and that
both carry the same release time. `pair_run` splits a run of the pair into the
two schedules' runs over the same times.

| Current Solidity body | Lean projection |
| --- | --- |
| `initialize(uint48,uint48)`, lines 38–44 | `Pair.genesis` sets both positive durations and uses the creating call's block timestamp. The fresh clone provides zero cursors and zero expiry sentinels. |
| `addStream(uint8,uint256)`, lines 56–68 | `PairReachable.fundPurchase` and `fundResolution` apply `addStream` to the selected schedule only. `addStream` reads the last cumulative record, writes the same ID at equal expiry or the next ID otherwise, and adds amount × funding time to the cursor. `funding_represents` links each record to all deposits through its ID, including multiple deposits into the same second. Any other `kind` reverts at the array bound and is not a successful call. |
| `_expired`, lines 123–134 | `expirySearch` has the two early exits and the upper-midpoint loop. `selected_eq_search` connects it to the 48-step search and `expiryBoundary` characterizes all funded IDs on either side of the result. `midpointFits` covers the guarded uint48 midpoint calculation. |
| `_integral` and `_preview`, lines 98–121 | `numerator_eq` gives the sum of each deposit's amount × min(quote time, expiry). `preview_total` subtracts the funding baseline and accounts for previously paid whole units. |
| `release`, `checkpoint` and `_release`, lines 71–96 | `Pair.release` applies `release` to both schedules at the same time and `Pair.preview` adds their quotes. `release` advances the cursor by payout × duration, decrements outstanding and records the settled expiry. `Pair.checkpoint` uses that transition only when wall time advances. Equal-time checkpoints in a subdivision return zero. |
| `preview`, lines 84–88 | `Pair.preview` is the sum of the two schedules' quotes. |

The initial call assumes a fresh authenticated clone whose capital ledger
initializes it exactly once, as in
[SecurityPoolCapitalLedger.initialize](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L90).
`PairReachable` describes successful authorized funding and release calls. It
carries the funding cap, timestamp and expiry fit conditions of the funded
schedule. Each record ID is at most its end timestamp, which gives the
expiry-ID bound on funding. `checkedReleaseBounds` proves that forward uint48
quotes and releases have ordered rate subtraction, sufficient outstanding, and
integral and cursor updates below the uint256 limit. The proof uses the logical
Solidity mapping and standard zero initialization. Clone bytecode and authority
decoding, gas, compiler correctness, rejected calls, transfer or ledger
eligibility accounting, and reinitialization are outside the projection.

The replay compiles the source-only lemmas in `Inv08Schedule`, `Inv08Prefix`
and `Inv08Expired` with the current proof. The search boundary proof adapts the
arithmetic from `Inv08SearchBoundary`. These dependencies are independent of
the earlier contract model.

## Current generated expiry search

`Inv08.MainExpiry.correct` executes the complete current `_expired` helper
through its storage-reference ABI and identifies the greatest funded expiry
reached by its timestamp. It reads the packed last/released IDs and expiry ends
through the captured schedule reference and the current three-field expiry
layout. `schedulesRegistered` checks the actual fixed array of two schedules.
The original midpoint arithmetic and 48-iteration bound are retained, with
`fuel+57` for the body and `fuel+58` for the internal call.

The helper assumes a fitting uint48 timestamp, ordered released/last IDs, and
that the released cursor is zero or its expiry has already passed. The boundary
theorem requires ordering only for funded IDs 1 through last; zero-filled
mapping entries beyond last need not be ordered. The recursive axiom audit
permits only standard axioms and native Boolean-equality facts. Eight fixtures
execute the actual helper for empty history, exact expiries, settled cursors
and both schedule positions.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-stream-search
```

This helper refinement is included in the complete initialized-history replay below. `--with-streams` still requests its original
full endpoint and scenarios; combining it with `--with-stream-search` does not
suppress that obligation. The earlier bindings retain their original source
checks. Moved generic midpoint and boundary declarations retain their names,
statements and proofs.

## Current generated integral helper

The complete current `_integral` helper now passes through its storage-reference
ABI, including both 48-bit parameter cleanups, the captured expiry alias and
its return expression, with `fuel+3` for the body and `fuel+4` for the call.
`Inv08.MainIntegral.call` computes
`(latestRate - expiredRate) * timestamp + expiredWeight` under the rate-order
and uint256 representability premises. It preserves caller storage, memory and
locals except for the requested return targets. Physical reads use the current
packed schedule header, expiry mapping and three-field expiry layout.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-stream-integral
```

Seven actual-body fixtures cover the empty schedule, rate difference, final
expiry, second schedule base, a large timestamp/product, rate underflow and
product overflow. The last two retain the exact arithmetic panic. The recursive
axiom audit permits only standard Lean axioms and native Boolean equality
checks. The arithmetic and interpreter execution lemmas use only standard
axioms. The generic member-read extraction preserves the search theorem's
statement and physical read premises.

This helper refinement is included in the complete initialized-history replay below. `--with-streams` still requests the full
original endpoint and scenarios, including when either helper flag is supplied.

## Current generated preview helper

`Inv08.MainPreview.call` executes the complete current `_preview` through its
storage-reference ABI. It checks the global release clock, calls the verified
expiry search, snapshots duration and cursor in generated order, calls the
verified integral helper and returns `(integral - cursor) / duration` with the
selected expiry. The body uses `fuel+63`; the internal call uses `fuel+64`.
Helper evaluation preserves storage and memory; the call performs only the
requested return assignments. Reads use the actual packed schedule and released-time fields.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-stream-preview
```

The `Ready` premises state fitting and forward time, ordered released/last IDs
and funded expiry ends, a released expiry that is zero or already reached,
ordered rate subtraction, a fitting integral, cursor at most integral and
positive duration. The complete initialized-history replay below derives these premises from
physically stored reachable funding history.

Eleven actual-body fixtures cover empty and active schedules, exact expiry,
rounding, prior cursor, settled history, both schedule bases and the exact
backwards-time error, division-by-zero panic, cursor-underflow panic and integral
overflow panic. The entrypoint also retains all fifteen search/integral fixtures
and their recursive axiom audits. The complete initialized-history replay below establishes the public checkpoint
claim; `--with-streams` still requests its original endpoint and scenarios
when combined with any helper flags.

## Current generated public preview

`Inv08.MainPublicPreview.selectorCall` executes selector `3274989370` through
`model.callTree`, including its uint48 ABI cleanup and nonpayable entry check.
It calls both verified private previews using the actual fixed-array storage
aliases at slots 1 and 5, divides independently for each period and adds their
quotes. The body uses `fuel+67`; the internal call uses `fuel+68`. The public
entry preserves storage and follows the generated entry balance handling.

`--with-stream-preview` requires this public selector proof and retains all
26 private query fixtures. Its premises require preview readiness for both
schedules and a fitting sum. The complete initialized-history replay below derives these premises from
physically stored reachable funding history. Twelve actual selector fixtures cover
empty schedules, unequal periods, partial and final vesting, future quotes,
either schedule alone, prior cursors, backwards time, zero duration, sum
overflow and nonpayable rejection. Recursive axiom audits retain the existing
standard-axiom and native Boolean-equality policy.

## Current generated release helper

`Inv08.MainRelease.correct` executes the complete current `_release` through its
storage-reference ABI and proves the accounting fields after the call. It calls
the verified preview, credits `payout × duration` to the cursor, debits payout
from outstanding and stores the selected expiry in the packed header. Duration
and last-expiry ID remain unchanged. The body uses `fuel+68`; the internal call
uses `fuel+69`. The public release advances the shared clock after both schedules;
the complete current public refinement below covers that write.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-stream-release
```

The release `Ready` premises combine preview readiness with payout at most the
stored outstanding balance. Cursor-update representability follows from the
preview bounds: `cursor + payout × duration ≤ integral < 2^256`. Full-width
storage reads already fit uint256. Modular slot separation holds for every
captured base, including wrapped slot addresses. The three writes follow the
actual generated evaluation order and layout.

The generic packed-digit and write lemmas moved without changing their
statements or proof text. Their original modules remain wrappers that retain
the original historical storage/binding dependencies. Current helper replay
uses the generic modules; explicit `--with-streams` still requests the full
original endpoint, scenarios and historical binding checks.

Thirteen actual-body fixtures inspect payout, cursor, outstanding, settled and
last IDs, duration, shared time and header padding. They cover empty history,
partial and final vesting, rounding, prior releases, both schedule bases,
nonzero padding, backwards time, zero duration, insufficient outstanding and
integral overflow. This entrypoint retains all 26 earlier helper fixtures and
all recursive axiom audits. The complete initialized-history replay below includes this entrypoint.

## Current generated clone authority

`--with-stream-release` also requires the current clone authority chain. It
executes the complete generated `word(0, 1)` reader, `boundAddress(0, 1)` and
`capitalLedger()` call wrappers, then the actual caller modifier. The size
guard requires 77 bytes: the 45-byte forwarder and a 32-byte ABI word. The
32-iteration loop decodes the full word; the address cast keeps its low 160
bits. No zero-padding premise is added for the upper twelve bytes.

`Inv08.MainCloneAuthority.authorized` proves that a clone-bound caller passes
the guard with `fuel+57`, preserving persistent state and caller locals while
allocating the generated temporary byte array. Complete body checks bind each
helper, and prefix checks identify this guard in current release, checkpoint
and funding. These prefix checks do not replace the remaining full public-call
and funding refinements. The word body/call use `fuel+42`/`fuel+43`; address uses
`fuel+48`/`fuel+49`; ledger uses `fuel+53`/`fuel+54`.

Twelve word-reader fixtures cover zero, one, full uint256, the top bit, a second
ABI word, invalid indices/counts, incorrect code lengths and checked overflow.
Fourteen ledger/modifier fixtures cover authorized and wrong callers, nonzero
upper padding, maximal addresses, zero binding, historical 65-byte layouts and
malformed clones. Accepted guard fixtures also check stored state, the caller
local and the single memory allocation. All 39 prior release/query fixtures
and their recursive axiom audits remain mandatory. Historical authority
modules and bindings remain unchanged. The complete initialized-history replay below includes this entrypoint.

## Current generated public release

`--with-stream-release` now requires the complete current public selector
`1769983756`, its internal call wrapper and the retained private helpers and
clone authority. The proof follows the generated resolution-then-purchase
order, snapshots the first quote, adds the independently rounded payouts and
writes the shared clock once after both schedule updates. The body and selector
use `fuel+76`; the internal call uses `fuel+77`. The public result includes the
actual entry balance handling and named return collection.

`selectorFromReady` starts from readiness and payout funding for both pre-call
schedules, a fitting sum, clone-bound caller, zero call value and a timestamp
at most the block clock. `PurchaseRecordsApart` separates the funded purchase
records, including record zero, from the three resolution slots written by
the first call. `purchaseView` and `prepare` derive the second call's readiness
and unchanged purchase quote from this finite footprint. The proof assumes no
global injectivity of mapping-slot hashes. Storage-congruence lemmas transport
readiness across public entry without changing its storage premises.

Fifteen actual selector fixtures inspect payout, both cursors, outstanding
balances, settled IDs and shared time. They cover empty history, unequal
periods, partial and final vesting, prior cursors, maximal uint48 time, exact
future/backwards-time errors, zero duration, insufficient funding, sum overflow,
wrong callers, malformed clones, nonpayable rejection and nonzero ABI padding.
Three repeated-call fixtures preserve the same final state and cumulative 21
units for `[7]`, `[1, 2, 7]` and `[1, 1, 2, 7]`. The entrypoint retains all 77
earlier helper, preview-selector and authority fixtures and all recursive axiom
audits. Historical full-stream endpoints remain mandatory when explicitly
requested with `--with-streams`.

These conditional public refinements are included in the complete
initialized-history replay below.

## Current public checkpoint

`prove_inv32.py --with-stream-checkpoint` checks the complete current generated
`checkpoint()` selector `3267675585`, its internal call and both clock branches.
The selector/body bound is `fuel+86`; the internal-call bound is `fuel+87`.
Every call authenticates the 77-byte clone, including an equal or older clock.
Those no-op branches return zero and preserve storage. An advancing clock passes
the checked uint48 conversion, forwards to the complete current public release,
and returns its captured result. Readiness is required only on that advancing
branch. The proof retains the nested release authorization and its allocation.

Eighteen actual selector fixtures cover advancing, equal and older clocks,
prior cursors, maximal uint48 time, exact timestamp overflow, division by zero,
insufficient outstanding funds, sum overflow, wrong callers, malformed clones,
nonpayable rejection and nonzero ABI padding. Four repeated-call fixtures use
`[7]`, `[1, 2, 7]`, `[1, 1, 2, 7]` and `[2, 1, 7]`; all produce the same final
state and cumulative 21 units. All 95 earlier fixtures and recursive axiom audits
remain required, for 117 fixtures in total.

These conditional generated refinements are included in the complete
initialized-history replay below.

## Current public initializer

`prove_inv32.py --with-stream-initialize` checks the complete current generated
`initialize(uint48,uint48)` selector `3214721827`, its internal call and exact
packed storage effects. The body/selector bound is `fuel+65`; the internal-call
bound is `fuel+66`. The theorem requires the actual purchase-duration freshness
check, two positive uint48 periods, a fitting clock and clone authority. It does
not require other schedule fields or unused header bits to be zero. Both fixed
array accesses are resolved through the generated named lvalue paths. The two
duration writes preserve neighboring packed fields, and the checked clock write
preserves its unused high bits. A storage certificate derives both resulting
durations and the shared clock, so a successful initialization is no longer fresh.

Thirteen actual selector fixtures cover positive and maximal periods, maximal
uint48 time, exact timestamp overflow, zero periods, repeat initialization,
wrong callers, malformed clones, nonpayable rejection and preservation of
neighboring packed data with nonzero clone authority padding. A noncanonical
raw uint48 argument produces exact checked-narrowing panic 17 through both the
selector and name adapters. These raw-value fixtures do not claim calldata ABI
decoder behavior. The entrypoint retains all 117 earlier fixtures and recursive
axiom audits, for 131 fixtures in total.

The complete initialized-history replay below derives genesis readback from
this initializer and retains all its fixtures.

## Current public funding

`prove_inv32.py --with-stream-funding` checks the complete current generated
`addStream(uint8,uint256)` selector `2102794451`, its internal call and all eleven
actions. The body/selector bound is `fuel+65`; the internal-call bound is
`fuel+66`. The proof retains the actual 77-byte clone authorization, fixed-array
kind bounds, clock agreement, expiry horizon, nonzero amount, checked outstanding
increment and uint128 budget cap. It resolves the captured schedule reference,
loads the previous three-field record and copies it into memory before the
append-or-merge decision. The packed count write preserves duration, settled ID
and unused header bits. The tuple assignment uses that saved record even when
it overwrites the same ID. The final cursor write follows the record write.

Readiness identifies the saved record with its actual storage read after the outstanding increment and requires the checked ID, rate, weight and cursor arithmetic to fit.
The post-state follows the concrete writes in source order. No global
mapping-hash injectivity is assumed. Storage-congruence lemmas carry readiness
across public entry without reducing symbolic mapping hashes. The internal-call
result retains both allocations: clone bytes and the previous-record tuple.

Twenty actual selector fixtures cover purchase and resolution funding,
same-expiry merging, nonzero-time cursor initialization, stale-clock error
priority, empty funding, the expiry horizon, budget cap, arithmetic and ID
overflow, invalid kinds, authorization, malformed clones and nonpayable
rejection. Failure fixtures inspect the restored outstanding balance. Authorized
funding of a zero-duration uninitialized schedule at time zero succeeds; the
source has no initialization guard. Raw kind `256` produces checked-narrowing
panic 17 through this value adapter, without claiming calldata ABI decoding.
All 131 earlier fixtures and recursive axiom audits remain required, for 151
fixtures in total.

The current generated history lift passes `prove_inv32.py --with-stream-history`.
Finite readback derives expiry selection, integral, payout and every private
preview/release arithmetic premise from the existing reachable pair model.
Private release preserves local schedule readback before the public function
writes the shared clock. Finite record/scalar separation proves that the
resolution-first and purchase-second updates preserve each other's schedules.
The final clock write establishes readback of the released pair.

For authenticated, nonpayable current checkpoint calls with fitting timestamps,
the lift proves each actual selector evaluation and correspondence over any
finite call sequence. Admissible subdivisions have equal aggregate payouts;
after both final expiries, both outstanding balances are zero and all funding
has vested. Equal and older clock calls retain their generated no-op behavior.
All 151 existing fixtures and recursive axiom audits remain required.

The represented-state entrypoint retains its explicit readback, reachability
and finite-separation premises. The initialized-history replay below derives
readback and mathematical reachability from actual generated calls.

## Complete current initialized funding history

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-stream-funded-history
```

This entrypoint proves current INV-08 from generated initialization, purchase
and resolution funding, and interleaved checkpoint calls. Initialization starts
with zero deployed storage and derives both positive periods and physical
readback. Funding snapshots the actual three-field record after the outstanding
increment, handles append and same-expiry merge, and preserves both schedules.
Lifetime bounds include budget reuse after releases and derive every checked
index, rate, weight and cursor premise. Checkpoints include advancing releases
and authenticated equal/older-clock no-ops.

The history records actual successful selector evaluations and the cumulative
amount returned by payment selectors. A single finite separation premise on
the final funded prefixes supplies every earlier prefix; no global mapping-hash
injectivity is assumed. The clone, nonpayable, clock, horizon, positive funding
and budget-cap conditions match successful initialized source histories.
Uninitialized funding remains a retained source counterexample and is not
silently treated as initialized history.

The exported `checkpointFrequency` theorem proves actual execution for both
fixed-funding subdivisions, equal aggregate payouts, and equal final
outstanding balances and cursors. `fullVesting` counts individually successful
deposits and earlier returned payments, leaving both outstanding balances zero
after their final expiries. `retainedRemainder` connects each physical cursor
after an actual advancing selector call to the numerator remainder.

All 151 existing fixtures, historical bindings, earlier entrypoints and
recursive axiom audits are retained. The pure funding-width and balance
arithmetic use only standard Lean axioms. The generated refinements retain the
existing native Boolean-equality audit policy. This closes the current INV-08
history gap and raises verified catalogue coverage to 51/74.

## Replay

Use Python 3, native solc 0.8.39, Lean 4.36.0 and the built Mathlib dependencies
in a checkout of the SolidCore revision pinned by the repository.

```bash
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 SOLIDCORE=/path/to/solidity-lean \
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
