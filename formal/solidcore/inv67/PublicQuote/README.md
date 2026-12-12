# INV-67 · Public redemption cash

This extends the raw accounting result in [Combined](../Combined/README.md) to
successful public redemption cash reads in its single-book, dedicated-tranche
projection. The source binding checks the current checkout against
main `4e35331bccf864d51559617cd82986ab517b20bc` and checks ordered Solidity clauses
along the routes below. Lean proves the correspondence of their cash formulas
on materialized inputs.

## Entry points and clocks

| Entry point | Cash path |
| --- | --- |
| `QuestionLedger.attoSharesToAttoEth` | `SecurityPool.quoteQuestionSettlement` → `SecurityPoolSettlement.quoteRedemptionAt` → book `quoteRedemptionThrough` |
| `SecurityPoolSettlement.quoteRedemption` | Book `quoteRedemption` at the stored book clock |
| Book `quoteRedemptionAt` | Book `quoteRedemptionThrough` with the supplied clock used for both arguments |
| Book `quoteRedemptionThrough` | Uses the supplied security-pool clock for finality and the clamped fee horizon for its local fee projection |
| `SecurityPoolSettlement.snapshotQuestion` | The claim cash field uses the stored-clock quote for the entire economic supply, when supply is positive and any frozen row belongs to the source book |

The settlement wrappers resolve the registered pool to its universe's book and
question ID. The engine's clock-aware wrapper uses the universe's security-pool
clock. Its fee horizon is that same clock during capital import, and otherwise
the security-pool translation of the earlier of capital effective time and
price validity expiry. The ledger clamps that horizon between the stored book
clock and the requested clock, then adds the fee-time offset. For an unfrozen,
unsealed clock-aware read the requested clock must lie between the stored book
clock and the native block timestamp, inclusive. Stored reads and already frozen
reads skip that local fee projection.

Start from the materialized `scaledQuestion` units, supply, deadline and
resolved frozen ID. If the fee mode is funded and the fee clock advances, use
`projectFees` with the difference of the two fee integrals and the question's
fee rate times its elapsed interval, capped at its fee end. The helper produces
local cash, total units, carry and question units. The fee-integral and fee-mode
lookups, clock conversion and Solidity checked-arithmetic success are input
premises. `projectFees_zero` recovers the original read inputs when both debits
are zero and carry is below the scale. An inactive fee branch leaves the inputs
unchanged directly.

Finality uses the requested finality clock even when accrual stops earlier.
Both the nonzero question deadline and the book's minimum finality cutoff must
be strictly below the finality clock. The stored route suppresses virtual
maturity for a sealed book. The clock-aware route returns zero for a sealed
unfrozen book. Zero economic supply returns zero cash. For positive supply
the requested shares must fit the supply. A foreign-source frozen row returns
zero cash after the share guard.

## Correspondence and common backing

- `read_active` dispatches the successful unsealed, unfrozen read using the
  strict source maturity predicate. `active_source` identifies the ordinary
  cash formula with `Account.quote` for the supplied holding.
- `mature_source` equates the inner mature quote amount to the funded
  question-specific reservation's cash and the outer amount to the resulting
  dedicated quote. The reservation view must have the same accounting fields
  as the read, and question units must be positive. With zero question units
  the mature formula returns zero and there is no reservation. The view quote
  uses the selected question only and does not apply the residual book update.
- `dedicated_source` identifies the cash from a same-source frozen row with
  the existing tranche quote. It requires the resolved row to be dedicated to
  the selected question, so the row's total units equal the question's units,
  and uses the frozen validity from Combined. In a pooled row the source reads
  the row's aggregate units; the dedicated theorem and its aggregate do not
  apply to such a row.

`observed_total` identifies the sum of successful source reads with the model's
`total`. The reads concern one unsealed source book, use a single timestamp
and minimum-finality cutoff, and list each active question or dedicated
tranche's question once. Each read is of that actor's supplied holding. For
clock-aware reads, the active fields must describe one coherent post-fee book,
with each question's locally projected units. Combined validity supplies unique
question and tranche IDs, per-question share validity, the aggregate active
unit cap, and valid dedicated tranches. For a subset, retain the actual holdings at the run endpoint and sum only
the selected observations. Each omitted raw quote is nonnegative, so the
subtotal is at most the full sum at the same timestamp.

`common_backing` bounds that sum plus excluded cash by total book cash. Each
ordinary or virtual active quote is at most the floor of its burned units'
pro-rata share of gross active cash. For a virtual reservation, the reservation
rounds down once and its share conversion rounds down again. Summing these
independent bounds uses the common active unit cap. This also handles a mature
question owning all book units: its reservation takes gross cash, and a partial
share quote against the reservation may exceed the ordinary carry-discounted
quote. Already frozen quotes use Combined's bound on the disjoint dedicated
cash. The observations do not spend cash or sequentially reprice the book.

`deposits_bound` composes common backing with a Combined run. At its endpoint,
cumulative raw payouts plus independently observed quotes are bounded by raw
deposits if opening active cash and the actor's opening frozen holdings were
zero. For this corollary the quote inputs must equal the endpoint accounting
fields, for example when the clock-aware read advances finality with zero fee
debits. A bound on a coherent book projected with nonzero fees is a fixed-state
result unless that book is separately related to the run endpoint. Contract-wide
reachability, pooled maturity batches, winning-outcome claims, and executable
payout sequences inferred from independent quotes are outside this result.

Run `LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash check.sh` here.
The check validates pinned Solidity source and its typed arithmetic closure,
compiles the existing Lean dependencies and this module in a temporary
directory, and checks the public theorem axiom reports. It requires no
deployment, historical replay, or network calls.
