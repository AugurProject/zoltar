# INV-67 partial reservation rounding

The proof bounds the actor’s realized redemptions plus its remaining public redemption quotes for every finite history represented by `PooledRun.Run`. It allows arbitrary opening cash, other holders, and positive actor claims on both sides of any partial reservation.

Applying the bound to Solidity requires matching the successful actor-owned calls on one funded, unsealed book to the run’s steps. The sequence excludes fee accrual, forks and operations by other actors. Each step needs its selected question or maturity cohort and a well-formed resulting state. The public quotes must read the same terminal book, holdings and clocks across every question the actor holds. The replay checks the Solidity expressions and reservation write order used in this projection. Deriving these witnesses for every admissible transaction sequence remains open. [Run constructors](../PooledRun/Accounting.lean) · [Ordinary mint and redemption steps](../Portfolio/Model.lean) · [Inherited assumptions](../Passive/README.md)

Write `S = 10^9` for the number of scaled units per raw unit. For a proper cut of `u` units from a book with weight `w` and scaled net cash `n`, the released scaled value is `v = floor(u*n/w)`. With aggregate actor claims `a` surviving and `f` frozen, the certificate records two quantities in scaled units.

- `rise` is the increase from `floor(a*n/w)` to `floor(a*(n-v)/(w-u))`. It is either zero or one.
- `savings` is the opening combined value `floor((a+f)*n/w)` less the separate opening surviving value and the newly frozen actor budget times `S`. It includes the effect of pooling and both raw-unit floors.

`partial_reserve` proves an exact balance for the source reservation. The scaled portfolio budget is active potential plus all frozen actor budgets times `S`. Each proper cut adds `rise + new carry` to the cumulative charges and `savings + old carry` to the cumulative credits. Its charge net of old carry is at most `(v mod S) + 1`. Ordinary operations, frozen burns and whole-book cuts require zero additional charge. `annotate` covers every run of the existing source projection, including partial cuts with inexact raw payment.

`observed_upper` bounds public endpoint quotes plus realized redemptions by deposits plus the nonnegative excess of opening scaled budget and charges over credits and terminal margin, divided down by `S`. The terminal margin is the scaled budget left after subtracting the actual public quotes times `S`. With zero opening actor holdings, the opening scaled budget equals the initial carry even if other holders supplied all opening cash.

`endpoint_bound` therefore proves deposits-only for every such history whose opening carry plus charges is strictly less than credits plus terminal margin plus `S`. Closing the literal invariant for arbitrary runs still requires a history-level bound covering that remaining raw-unit threshold or a stronger source argument. The one-scaled-unit bound on the residual floor is local to each cut.

With zero opening actor holdings, `tranche_bound` gives a bound that can be read directly from the opening and closing books. Withdrawals plus all closing quotes are at most deposits plus one raw unit per added tranche. Each partial reservation has a release remainder below one raw unit and a surviving-value increase of at most one scaled unit. Whole-book reservations have zero charge, while frozen burns replace a tranche in place. The induction includes tranches present before the actor's first operation. In particular, if the tranche count is unchanged, the withdrawals and closing quotes are covered by deposits. For a history adding tranches, this ceiling alone leaves the deposits-only conclusion open.

Run from the repository root with Lean 4.36.0 and the repository's pinned solc 0.8.39.

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv67/Rounding/replay.sh
```

The replay uses the Passive source binder, recompiles the imported accounting modules and checks the printed axiom reports.
