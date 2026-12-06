# INV-50 purchase accounting at `69f7472544`

For a successful ordinary purchase, let `C` be the raw collateral cash,
`Q` the raw principal returned by the settlement book at the charge quote,
`A` the configured annual basis points, `P` the configured purchase period
in seconds, and `M` the minimum purchase fee in raw collateral units.

```text
B = min(C, Q)
D = 10,000 × 365 × 86,400
N = B × (A × P)
R = ceil(N / D)
F = max(M, R)
```

[PurchaseAccounting.lean](PurchaseAccounting.lean) proves both branches of
the exact base and minimum selection. It reuses [PeriodFee.lean](PeriodFee.lean)
to show `N ≤ R × D < N + D`, with equality on the lower side exactly when
`N % D = 0`. The constructor bounds `A ≤ 10,000`,
`86,400 ≤ P ≤ 30 × 86,400`, and `M < 2^128` imply that the factor
`A × P` and positive denominator fit uint256, `P` fits uint48, and
`R ≤ B ≤ C`. A uint256 cash input therefore gives a representable ceiling
and final fee. The numerator is a mathematical product. The correspondence
uses the full-precision floor-and-remainder behavior of OpenZeppelin
`Math.mulDiv(..., Math.Rounding.Ceil)`, including its checked rounding
increment. Earlier calls in the principal quote have their own success and
arithmetic requirements.

## Source correspondence and admission

[SHA256SUMS](SHA256SUMS) checks baseline bytes for the fee-relevant Solidity
files. The links below describe the manual source-to-model correspondence.

- The [root](../../../../solidity/contracts/statoblast/SecurityPool.sol)
  captures the configuration as immutables and uses its root-bound
  [quote helper](../../../../solidity/contracts/statoblast/SecurityPoolPurchase.sol).
  The helper reads the current universe book and calls
  [`quoteMintPrincipal`](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L81).
  The empty-book branch returns cash. The other branch calls
  [`rawValue`](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol#L22)
  with ceiling rounding. The helper uses this returned principal in the
  minimum with cash, then applies the period ceiling and the configured floor.
- [Services](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L49)
  prepares the canonical question ledger, checkpoints capital, and then
  quotes `F`. It enforces the buyer's fee budget, pulls cash and fee, and
  checks available capacity. The capacity helper checks fork readiness,
  fork status, price validity and cash funding before computing active
  eligible commitment less demand, floored at zero. These reads govern
  admission after the charge quote.
- Services forwards the charged fee through
  [the ledger mint callback](../../../../solidity/contracts/statoblast/QuestionLedger.sol#L181).
  The mint consumes the prepared cash authorization. The authenticated
  callback clears the preparation and funds the same fee via
  [`fundVestedFees`](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L345).
  The collateral pulls check exact token balance changes. A zero fee
  skips stream funding.

This correspondence assumes successful calls through the canonical root,
Services, question ledger, settlement and capital contracts with their
configured authorities, a successful principal quote, and successful
admission, transfers and callbacks. The Lean model takes the observed
principal as an input for the fee calculation. The comparison below
derives that input from settlement reads in the successful domain.

## Idle capacity and the charge quote

The comparison follows the settlement state through the commitment update
and then through the purchase. Match the root, universe, book, question,
positive purchase cash and fee configuration across the two paths.

1. [`_setCommitment`](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L217)
   checks that the universe is open and checkpoints before settling the
   owner or changing commitment weights. On the active path,
   [`_checkpointAccounting`](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L305)
   calls Services through the earlier of capital effective time and
   `priceValidUntil`, then credits the two vesting streams to capital.
   [Services](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L123)
   reads the book clock and sealed flag, converts the cutoff to security
   pool time, and caps it at the current security pool time. For an
   unsealed book it first pauses enabled fees if the cutoff precedes
   effective time, accruing to the later of the previous book clock and
   the converted cutoff. It then checkpoints the book to the current
   security pool time. The call collects fee escrow and synchronizes
   demand at each of these steps. Accrual can change book cash, book units,
   and fee carry. Collection debits the separate fee escrow, and Services
   credits capital and synchronizes demand from the resulting book cash.
   See [fee-mode changes and checkpoints](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L287),
   [aggregate accrual](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L414),
   and [fee collection](../../../../solidity/contracts/statoblast/SecurityPoolSettlement.sol#L301).
2. After that checkpoint, owner settlement, index changes, cure and
   retirement affect capital accounting. Growth's report authorization
   and exposure validation read the price feed. These operations preserve
   the checkpoint's settlement book and question reads. The commitment
   change can affect eligibility and fee allocation to providers.
   See [owner settlement](../../../../solidity/contracts/statoblast/SecurityPoolCapitalState.sol#L169)
   and [growth authorization](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L75).
3. [Services purchase](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L49)
   prepares the canonical question ledger, checkpoints capital again, and
   reads the charge quote before pulling either collateral amount.
   Match preparation on the two paths. With a ready universe and an
   existing canonical ledger, preparation keeps the selected settlement
   book and question state. Preparation can also activate a child or
   register a ledger, so in the general comparison the settlement state
   used by the purchase checkpoint must account for preparation's effects.
   The mint callback's `setDemand` checkpoint and the funding checkpoint
   occur after Services has fixed the charge.
   See [purchase preparation](../../../../solidity/contracts/statoblast/SecurityPool.sol#L340)
   and [the mint callback](../../../../solidity/contracts/statoblast/SecurityPoolServices.sol#L77).

**The catalogue-wide no-discount clause remains open for unmatched checkpoint
histories.** Equal settlement reads imply equal charges, as do two quotes
whose principals both reach the cash cap. An additional commitment checkpoint
can split a conversion even at unchanged configuration. For any previous
charge `F > M`, `covers_charge` gives the exact remaining obligation: the
later quote’s numerator must exceed `(F − 1) × D`. A previous charge equal to
the minimum is covered by construction.

A sufficient match across the two paths is the same starting settlement
state relevant to checkpointing and the same settlement-affecting steps in
order. Match the selected book, Services and book fee enablement, funding state,
book clock and fee-time offset, fee-rate and funded-mode history, question
and freeze state, and the inputs that determine the checkpoint times and
pause branch. In particular, match effective time, `priceValidUntil`,
the universe clock conversion and the resulting cutoff and current book
timestamp at each checkpoint. With those inputs, settlement accrual and
fee materialization use the same reads even if capital allocates the
resulting fees differently. A control path that omits the update
checkpoint can also match if that checkpoint leaves the relevant
settlement reads stable. For example, with matched preparation, an
already-current book clock and no stale-price pause, a same-time
checkpoint has no elapsed fee interval. Across elapsed intervals, a
shared final timestamp alone does not establish a match. An earlier
checkpoint may split the fee conversion, moving cash, units and carry
before the purchase checkpoint.

At the quote, [`scaledQuestion`](../../../../solidity/contracts/statoblast/SecurityPoolSettlementBook.sol#L110)
materializes the target question's units from stored units, its rate
and interval, the book fee clock and funded seconds. The quote uses
those units, outstanding outcome supply and stored fee-principal weight,
along with book units and scaled net cash (`raw book cash × 10^9 − fee
carry`). [Settlement pricing](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol#L64)
floors the added units at the net index. For a first mint the increment
uses added units. For an existing supply it floors minted shares from
added units, supply and materialized question units, then rounds the
proportional principal-weight increment up. Raw principal is cash for
a zero-unit book and otherwise the increment converted at the net index,
rounded up. The successful domain also requires an active, cash-funded
book, an unfrozen and unscheduled question, the minimum exchange rate
where applicable, and the source's precision and width checks. These
guards establish success and the arithmetic domain. They supply no
additional numeric operands to the fee formula.

`settlementReads_sameBase` derives equality of the two cash-capped bases
from equality of net cash, book units, materialized question units,
outcome supply and fee-principal weight. The fee equality follows at
fixed configuration. The existing both-cash-capped result also applies
when both raw principals reach the cash cap. The checkpoint argument is
manual source correspondence. Lean checks the relational arithmetic at
the actual post-checkpoint quote reads.

## Stream duration and denominations

The root creates the purchase stream with `P` and the resolution stream
with its separate configuration. The
[deployer](../../../../solidity/contracts/statoblast/SecurityPoolModuleDeployers.sol#L52)
initializes the fresh authorized purchase stream clone with `P`, and
capital stores that clone as `feeStreams`. The ordinary fee path checkpoints
and calls `feeStreams.addStream(F)`.

`ordinaryFunding` applies
[INV-08's reachable transition](../../inv08/Current/Inv08Current.lean)
from a correctly initialized clone with duration `P`. Funding requires
`F > 0`, a cursor checkpointed to the funding block timestamp `T`,
`T + P < 2^48`, and outstanding plus `F` below `2^128`. These are
successful stream funding premises in addition to quote arithmetic fit.
The resulting deposit has stored expiry `T + P`, even when multiple
deposits share an expiry record. The added contribution to the vesting
numerator at a forward time `t` is exactly
`F × min(t − T, P)` with denominator `P`. Thus its schedule begins at
funding and saturates at the full budget at expiry. INV-08 accounts for
whole-unit releases and the retained remainder on the combined stream
history, with full release at or after the last stored expiry for a
schedule that checkpoints through that time. Capital's allocation of
released amounts to eligible providers is outside this stream calculation.

The exact scheduled purchase rate is the rational `F / P` in raw
collateral units per wall-clock second. The holding path calls
`_periodFee` with period one and reads the scaled question
`feePrincipalAttoEth` from `scaledQuestion`. The result is a rate in
scaled settlement weight units per native fee second, subject to fee budget,
reserve and horizon normalization. Fee weights convert through the book's
cash and unit balances and scale, with fee carry. The ceiling lemma and
the period-versus-seconds result in `PeriodFee.lean` concern rounding
in a common denomination. At a unit conversion index, `scaled_period_comparison` compares the raw
period charge with repeated scaled per-second charges after expressing both
in scaled units. The raw charge is no larger precisely when its rounding
excess times the scale is at most the per-second excess times the period.
If the scaled per-second charge divides exactly, `exact_scaled_second`
reduces that condition to exact divisibility of the raw period charge.
**The catalogue’s provider-rate clause remains unproved.** The arithmetic
condition can fail even at a unit conversion index. If the scaled
per-second charge divides exactly and the raw period charge does not,
the raw purchase schedule is faster in that comparison.

A statement about actual provider receipts additionally needs to relate
the cash-capped quote increment to the question’s holding principal.
The holding path normalizes its rate and end against its fee budget,
accrues over active native fee seconds, and converts debited weight using
the book index and incoming fee remainder. Services credits whole raw
timed fees to capital. The purchase stream runs in wall-clock time.
A provider-level comparison must account for both paths’ whole-unit
release and allocation to eligible positions at the comparison times.

## Checkpoint and provider comparisons

When one settlement checkpoint subdivides the same total fee-weight debit,
the closing unit count is unchanged and the net cash difference is at most
one scaled unit. The checkpoint proof gives the exact threshold on the
later mint quote that preserves the earlier charge. Establishing that
threshold for all reachable comparisons remains open.
[Checkpoint proof and replay](../Checkpoints/README.md)

At matched allocation states, ordered raw credits give ordered provider
balances when outstanding fees and successful payouts are counted together.
The difference is bounded by the extra collateral assigned. This result
still requires the raw purchase and holding credits at the corresponding
times to satisfy the comparison.
[Provider accounting and replay](../Distribution/README.md)

## Replay

Use Lean 4.36.0, solc 0.8.35, Python 3 and the repository-pinned SolidCore
checkout with built Mathlib dependencies.

```bash
LEAN=/path/to/lean SOLC_035=/path/to/solc-0.8.35 SOLIDCORE=/path/to/solidity-lean \
  bash formal/solidcore/inv50/Current/replay.sh
```

Replay verifies the focused source hashes, runs published INV-08's
fee-stream source, ABI and layout check, and compiles the source-only
INV-08 dependencies and both current INV-50 Lean files in a temporary
directory. Lean treats warnings as errors and checks theorem axioms
against the standard allowlist.
