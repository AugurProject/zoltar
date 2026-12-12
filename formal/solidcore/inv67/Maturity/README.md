# INV-67 maturity reachability

`Maturity.Reachability` tracks one question in an operational, unforked
settlement book. It distinguishes question end, the question's reported
settlement deadline, the book's minimum finality cutoff and the book clock.
The model projects successful calls with representable operands, zero
holding-fee accrual, zero resolution-fee units, and funded active releases.
It tracks carry and gross escrow creation even when fee rates are zero.

- A purchase needs no escalation game, native time strictly before question
  end, no frozen claim and a zero deadline. It preserves those state fields.
  Clock advancement alone cannot schedule finality.
- The ordinary reporting deposit deploys or uses the escalation game. The
  authenticated game callback converts the reporter's normalized deadline to
  settlement time. The book checkpoints, stops the holding-fee stream and
  writes the deadline, provided the old claim is live and not already mature
  and the new deadline is zero or at least the current settlement time.
  Even a report that writes zero leaves the public mint gate closed.
- The operational complete-set burn first calls the question checkpoint.
  Once book time is strictly greater than both the nonzero deadline and
  the minimum cutoff, that checkpoint reserves the whole positive-unit
  question. The burn deducts shares and their claim units from the dedicated
  frozen claim, spending its raw cash with zero carry. The post-burn
  scheduled refresh checkpoints again and preserves the existing reservation.
  Mere fee checkpoints at universe level do not reserve this question.

The binder pins the relevant Solidity bodies and their call sites to the
INV-66 baseline. The inherited binder type-checks the settlement arithmetic
closure. The projection treats a successful canonical reporting call, its
normalized deadline, and the monotone clock conversion as inputs. It does
not derive game timing from REP balances, reconstruct prior holdings, or
simulate deployment, authorization, token transfers or callbacks. It
assumes no independent reporting, fork, seal, bulk freeze, top-up, share
transfer, or callback reentry within the restricted round trip.

## Checked results and Portfolio interface

`Reach.activeRun` erases clock-only checkpoints and projects a trace into
`Inv67.Run` when the opening state is unscheduled and no reporting event
occurs. Here “deposits-funded” means purchases, complete-set burns and
checkpoints only. An unscheduled opening requires no reporting game, a zero
deadline and no frozen claim. The proof shows that these conditions persist
even when the clock passes question end. `deposits_funded_allowance` then
applies the existing scaled opening budget to the final redemption quote
and cumulative withdrawals. The same result applies at any finite prefix.

`Step.no_report` is the per-question companion to the active Portfolio
transition interface in [Portfolio/Model.lean](../Portfolio/Model.lean).
It returns an `Inv67.Step` on the selected account or an unchanged
account with zero deposit and payout. For a Portfolio mint or redemption,
use the selected `Portfolio.Book.account` as that account, preserve the
other questions' scheduling fields, and retain the existing book
well-formedness, fundedness and target conditions in `Portfolio.Step`.
A projected checkpoint is a book stutter under the zero-fee assumptions.
This module imports `Inv67` alone. Its result establishes the maturity
precondition for that composition, while Portfolio owns aggregate
valuation and funding. Reservation itself changes active book weight and
can alter other questions' quotes. It is not a Portfolio replacement step.

`held_partial_burn_crosses_deadline` checks a no-fee trace starting with
three complete sets in a funded shared book. The actor already holds the
sets when reporting installs a deadline. At equality the checkpoint leaves
the claim live. One tick later the burn's checkpoint reserves four raw
units from the eight-unit book, adds 0.8 raw units of fractional active
carry, and leaves `2 × scale` of active weight backing other
questions. Burning two of the three sets pays two raw units from the
frozen book and leaves one set with a two-unit raw quote. The corresponding
ordinary active burn would pay three. A separate example buys three sets
before question end and burns them after question end without reporting.

The allowance theorem covers histories that start unscheduled and stay
within the stated operations. A pre-existing scheduled or frozen opening,
or a history that installs a deadline, is outside that theorem's domain.
The concrete scheduled trace satisfies its own opening raw budget, but
does not establish an allowance theorem for arbitrary frozen burns,
mature reservations, or combined active and frozen portfolios. A proof for
those histories needs a budget that follows both the reserved cash and
the active backing through the reservation.

## Focused check

From the repository root, with Lean 4.36.0 and native Solidity
0.8.39+commit.ce47f2c8 on PATH:

```sh
bash formal/solidcore/inv67/Maturity/check.sh
```

Set `LEAN` and `SOLC_039` to override the executable paths. The check
compiles only the INV-66 and INV-67 arithmetic dependencies and this
module into scratch space, verifies source pins and axiom reports, and
checks the scheduled and unscheduled examples.
