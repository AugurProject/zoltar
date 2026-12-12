# INV-67 · Public redemption cash after pooled maturity

`deposits_bound` bounds cumulative raw payouts plus the sum of the actor's
public raw redemption cash at any endpoint of a finite `PooledRun.Run` by
cumulative raw deposits. Opening active cash and the actor's opening frozen
holdings must be zero. Opening escrow and frozen cash can be positive.

`observed_total` identifies that sum with three kinds of independent reads
against one endpoint:

- An unfrozen, immature question uses the ordinary active quote.
- An unfrozen, mature question uses the virtual question-specific reservation
  on the same active book. The public deadline and minimum-finality cutoff
  must both be strictly below the finality clock, and the deadline must be
  nonzero.
- A frozen question converts the actor's shares using its own units and
  supply, then prices the resulting units using its tranche's **aggregate**
  units and cash. A zero burn pays zero. A positive burn of all tranche
  units takes the full-release branch. `frozen_source` uses the existing frozen withdrawal
  correspondence with the aggregate row.

`common_backing` applies the active part of `PublicQuote.common_backing` to
the active book and `PooledFrozen.quotes_le_budget` to each frozen tranche.
`PooledRun.Run.accounting` charges realized payouts against that same
budget along the mixed trace. Active virtual reservations do not update
the endpoint or change later observations.

## Concrete premises

- Supply a successful modeled trace on an operational, unsealed source book.
  [PooledRun](../PooledRun/README.md) specifies the transition premises,
  including funded releases, active well-formedness, agreement with the
  post-accrual freeze inputs, and the equality between the modular deadline
  prefix delta and the tracked cohort's units. Concrete index maintenance,
  freeze history, and later burns must justify that projection.
- Materialize one endpoint for one actor and source book. Match its raw cash,
  carry, total units, and each question's units, economic supply and actual
  holdings. Supply distinct question IDs across active and frozen positions
  and distinct tranche IDs. The source's resolved frozen ID must be zero for
  each active question and must identify the corresponding nonzero,
  same-source tranche for each frozen question. Supply the actual cash and
  aggregate units of each such row from that endpoint. The routing premises
  are witnessed in `Endpoint`; they are not derived from run validity.
- Supply the stored book clock, finality cutoff and question deadlines.
  Stored reads use the stored clock. Through reads share one finality
  clock and satisfy the modeled clock range. The endpoint must be unsealed.
  Match the applicable clock conversion, fee mode, fee horizon and clamp,
  fee offset, integrals, per-question debits, and checked-arithmetic
  success as described in [PublicQuote](../PublicQuote/README.md).
  The active values **after** any local Through projection must agree
  with the run endpoint. For example, an inactive fee branch or zero
  debits with carry below the scale leaves these inputs unchanged.
  A nonzero fee projection requires a separate endpoint correspondence.
- Supply the successful cash read for each listed holding through
  `Observations`. These premises connect the Solidity reads to
  `PublicQuote.readCash` using the endpoint fields. The model accepts
  zero-supply and zero-share reads as well. To read the sum as the actor’s
  entire outstanding cash, the projection must cover every position where
  the actor holds shares. A subtotal of distinct reads is bounded by the
  full sum by nonnegativity, with the same endpoint holdings throughout.

The source binders check the relevant Solidity clauses and typed arithmetic
inputs. The Lean result is a cash bound on materialized complete-set quotes.
It does not establish contract-wide reachability, model fee-moving or repair
transitions, cover sealed or foreign-source projections, prove winning-outcome
claims, or turn independent quotes into an executable redemption sequence.
As in PublicQuote, the cash field of a positive-supply snapshot uses the
stored route for the entire economic supply, so it fits the holding-based
statement only when that request matches the modeled holding.

## Replay

From the repository root, run

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv67/PooledQuote/check.sh
```

The check reuses the Reservation, PooledFrozen (including Frozen), and
PublicQuote source binders and compiles the existing Lean dependencies and
the new correspondence in a temporary directory. It audits the new public
theorems' axiom reports with Lean 4.36.0.
