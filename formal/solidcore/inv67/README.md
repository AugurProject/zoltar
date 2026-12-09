# INV-67 · Complete-set round trips

The [portfolio proof](Portfolio/README.md) covers cumulative deposits, withdrawals and the combined redemption value across questions on one active book. The [maturity proof](Maturity/README.md) checks when a purchase-only acquisition history stays on that active path and gives a separate scheduled-opening example. The opening-allowance theorem below concerns ordinary active redemptions.

This package checks the cumulative collateral bound in the
[INV-67 catalogue entry](../../../docs/reference/invariants.html#inv-67)
for ordinary successful active-book accounting on one question in one
book. It pins the current settlement sources and catalogue to the same
source baseline as the adjacent INV-66 package.

## Checked results

For ordinary public purchases and redemptions in a funded, unscheduled
book at a common accounting clock with zero fees, the public-call proof
derives complete sets from the actor’s three outcome-token balances.
With zero opening complete sets, payouts plus the remaining quotes across
questions are bounded by deposits even if the book opens with incumbent
cash. [Public-call proof and projection assumptions](PublicRun/README.md)

- `no_profit_zero_holdings` proves that cumulative raw withdrawals plus
  the raw quote for all still-held shares are at most cumulative raw
  deposits. At the start the actor owns zero shares and either the book
  has zero carry or static outside ownership prevents the actor from
  accessing a last-book payout. The theorem applies at every finite
  prefix, including the empty prefix and the final burn.
- `finite_redemption_bound` permits pre-existing holdings with an
  explicit raw allowance. In a potentially exclusive book, the allowance
  must cover the actor's initial scaled net claim plus all initial
  fractional carry. With static outside ownership it need only cover the
  initial scaled net claim. The condition uses scaled value, so flooring
  the opening quote alone is insufficient as a general budget rule.
- `funded_iff_requiredCash` checks the cross-multiplied form of the
  Solidity funding test. `Step.keeps_funded` preserves it for a funded
  active step. A mint into an empty book uses the canonical 1:1 target
  (the lemma allows any target at most 1:1). A last release leaves zero
  weight and clears carry and cash. Resetting to 1:1 at that point
  preserves funding, so the step argument can be applied again.

The proof uses the fixed outside balance twice. At the question layer,
outside attoshares retain at least as many claim units after the
source's unit price rounds up. At the book layer, outside claim units
retain at least as much scaled cash after the net cash price rounds up.
In each layer the ceiling allocation to outsiders is complementary to
the actor's floor allocation. INV-66 supplies the existing-mint credit
cap, the partial and last burn arithmetic, and the exact net backing and
escrow changes.

The model tracks raw book cash and raw fee escrow separately. Whole raw
units moved into escrow never enter the payout or still-held value. In a
non-last funded redemption, the raw payout floors the scaled release
and its fractional part joins carry. A last-book release pays all
remaining book cash and clears carry. Static ownership can be either
unburned attoshares held by others in the same question or positive
backing weight in other questions on the book. Both cases keep the
actor's burn below the book's positive total weight. Where last payout
is possible, the proof includes fractional carry in its scaled
potential throughout the run.

## Catalogue clauses on main

The catalogue text at main `4e35331bcc` (`docs/reference/invariants.html`, `inv-67`), sentence by sentence:

| Clause | Theorem |
| --- | --- |
| Any sequence of complete-set mints and redemptions by one actor on one settlement book, starting when the actor holds no attoshares on that book, returns at most the raw collateral the actor deposited during the sequence, provided nothing else happens in between (no other actor's operation, no fee accrual, no fork). | `Inv67.Portfolio.no_profit_zero_holdings`: for a `Run` from a book where every question has `held = 0`, `withdrawn + aggregateQuote ≤ deposited`. It needs no carry premise, because the zero-holdings allowance is the floor of carry below one scale unit. `Inv67.no_profit_zero_holdings` is the single-question form. The `Run` steps contain only the actor's mints and redemptions at a common clock with zero fees, so the "nothing else" proviso is the model's scope. |
| After each step, withdrawn collateral plus the redemption value of the attoshares still held is at most the deposits since the sequence began. | The same theorems hold for every `Run` prefix, including the empty one. The quote term is the redemption value of the shares still held. |
| This holds whether the actor holds a question alone or beside other holders, and when it redeems the last units of a book. | `Inv67.finite_redemption_bound`: `count = true` covers a potentially exclusive book, and `shared` covers static outside ownership. The `redeem` step includes the last-book release, which pays all remaining cash and clears carry. |

The "starting when the actor holds no attoshares" wording is the catalogue change since `de4776bf54`. The existing zero-holdings theorems cover it without any statement change.

## Source and execution boundary

`Step` projects `SecurityPoolSettlementBook.mint` and the unsealed,
unfrozen, non-mature branch of `redeem`. The latter reaches
`_releaseUnits` with funded carry enabled. The quote is the matching
`quoteRedemption` branch at the book's current clock.
`quote_source` checks its zero, non-last and last cash formulas. The
binder checks the exact pinned source, resolves the settlement math
through the INV-66 typed AST checks, and checks the additional quote,
clock, funding and reset clauses.

`Run` assumes well-formed projected accounting at each boundary, with
actor holdings within question supply, question units within book
weight, zero weight for a question with zero supply, backed fractional
carry, and zero cash for an empty book. It assumes successful calls
with representable Solidity operands, a funded opening book with the
appropriate target, unchanged fees, no share transfers or other
actors' operations, and no fork or seal during the run. A fixed book
clock with an already non-mature question is one way to stay within
the selected ordinary branches. A book prepared by a fork can serve as
an initial state if it meets those assumptions.

The catalogue is broader than this proof. Advancing to maturity may
reserve the entire question into a frozen book before the actor burns
shares. Frozen claims, mature reservations, other runoff paths, and
fees accrued inside an operation are outside the transition model.
The source correspondence uses successful-call arithmetic projections
rather than an EVM simulation. Authorization, token burns and
transfers, persistence, the derivation of the starting state, and
the implementation of full-width `mulDiv` are outside the proof.
Deposits count only cash credited by the actor’s mints. Repairs during the run are outside the model. Cash from an earlier repair enters through the opening book balance. Purchase fees at the public
entry point are outside that accounting boundary.

## Several questions in one book

The [portfolio proof](Portfolio/README.md) sums the actor’s outstanding
quotes over the book’s questions. A public zero burn can also checkpoint
a different question and reserve its matured backing. The
[reservation projection](Reservation/README.md) includes those changes
to active cash, weight, escrow, and fractional carry.

For any finite prefix of those modeled operations, if the book opens with
zero active cash, withdrawals plus remaining quotes are at most the actor’s
deposits. Opening escrow and frozen cash can be positive. With nonzero
opening active cash and zero actor holdings, the deposits-only conclusion
follows under either of two sufficient conditions. In
`deposits_of_opening_cash_covered`, closing escrow and reserved frozen cash
cover the sum of opening active cash, opening escrow, and opening frozen cash. In `Ledger.deposits_of_rounding_budget`,
opening carry plus accumulated rounding charges stays below accumulated
savings plus one raw unit in scaled terms. Whether the relevant prefunded
histories always meet a sufficient condition remains open.
The argument also assumes that the actor’s own redemptions stay on the
modeled path. [Deposits theorems](Deposits/Accounting.lean)

## After a funded reservation

When a single question has a dedicated frozen tranche, its holder can burn
shares in any sequence of partial and final redemptions. At every prefix,
the raw cash already withdrawn plus the quote for all remaining shares
fits within the holder’s opening tranche quote. The proof derives that
opening quote from the cash and units assigned at reservation.
[Frozen redemption proof and replay](Frozen/README.md)

The combined proof follows a question from the active book into a fresh
dedicated tranche. It counts payouts, outstanding active quotes and
outstanding frozen quotes once each. If active cash opens at zero and the
actor has no opening frozen shares, their sum fits within the actor’s
deposits at every prefix. Opening escrow and frozen cash belonging to
other holders may be positive. The theorem assumes a funded active book
at each modeled boundary and consistent question and tranche identities.
It leaves positive opening active cash and pooled maturity tranches open.
[Combined theorem and replay](Combined/README.md)

With zero opening active cash, the same mixed trace can start with actor
shares in dedicated frozen tranches. The sum of the actor’s actual opening
frozen quotes then suffices as an allowance above deposits. The proof
tracks the unquoted cash in each tranche through burns and reservations.
[Frozen opening allowance](FrozenAllowance/README.md)

For a pooled frozen tranche, sum the actor’s scaled claim units over its
questions at entry. The opening raw budget is that sum times the tranche’s
cash, divided by its total units and rounded down. Every burn prefix keeps
payouts plus the sum of remaining per-question quotes within that budget.
This bound uses the cash actually reserved. The mixed pooled trace carries the reserved cash and units into the new
tranche and accounts for the residual active backing, carry and escrow.
With zero opening active cash and no opening frozen actor holdings, it
bounds payouts plus the active and frozen quotes read from the same
modeled endpoint by deposits. Each event must project the same source
book coherently. The freeze event covers the settlement-book subcall;
a caller such as `topUp` can subsequently deposit repair cash outside
this trace. The theorem assumes the selected questions form the mature cohort and their summed weight equals
the stored maturity-prefix difference.
[Mixed pooled trace](PooledRun/README.md)
[Pooled-tranche theorem and replay](PooledFrozen/README.md)

For a book whose active questions and stored index reads agree with the
modeled schedule history, `Projection.selects` derives the cohort and its
weight from the prefix difference. Multiple questions may share a deadline,
and either cumulative prefix may wrap. The active weight must fit a uint256.
[Maturity cohort proof and replay](Cohort/README.md)

At a common observation time, a public redemption quote may project a
mature reservation before a frozen tranche is stored. The public-quote
proof sums these reads against the same backing, including when one
question owns all active units. Under the combined theorem’s opening
conditions, payouts plus the independent public quotes stay within deposits
if their post-fee inputs match the run endpoint. This result covers active
questions and dedicated frozen tranches.
[Public quote correspondence](PublicQuote/README.md)

For a pooled frozen tranche, each question's public quote uses its own
share conversion and the shared tranche's cash and units. If all reads
match one mixed-run endpoint, cumulative payouts plus their sum stay
within deposits when opening active cash and opening frozen holdings are
zero. [Pooled public quote theorem and replay](PooledQuote/README.md)

## Focused check

From the repository root, with Lean 4.36.0 and native Solidity
0.8.39+commit.ce47f2c8 on PATH:

```sh
bash formal/solidcore/inv67/check.sh
```

Set `LEAN` and `SOLC_039` to override the executable paths. The script
compiles the required INV-66 import from source as a dependency in
scratch space, checks the new theorem axiom reports, and evaluates
scenarios for an empty-book round trip, same-question shared ownership
with whole-unit escrow, and a final release with inherited carry.
