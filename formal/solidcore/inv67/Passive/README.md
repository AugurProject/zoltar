# INV-67 with incumbent cash and shared frozen claims

`deposits_only` proves that cumulative payouts plus the sum of the actor’s current public redemption quotes cannot exceed the actor’s cumulative book deposits, at every covered prefix. Opening active cash, escrow and frozen cash can all be positive. The actor starts with zero complete sets in each active and frozen question. Other holders may own shares of the very questions the actor trades. [Catalogue](../../../../docs/reference/invariants.html#inv-67) · [Lean proof](Passive.lean)

## What reservations the proof covers

A history may interleave ordinary funded mints and redemptions, pooled reservations of matured questions and burns from existing pooled tranches. Every step projects to the corresponding `PooledRun.Step`. Purely ordinary histories allow arbitrary incumbent balances and mint or redemption rounding. For each pooled reservation, either of these facts suffices.

- The remaining active questions have zero aggregate actor claim units. This includes a full-book reservation, a reservation before the actor starts trading, and a partial reservation that moves all the actor’s positive active claims. Both conversions in the reservation may round. The actor can own part of the resulting tranche beside passive holders.
- The reserved weight receives an exact whole raw collateral amount at the pre-reservation net index. For reserved weight `u`, book weight `w`, and net scaled cash `n`, this means `u × n = raw × scale × w` for some natural `raw`. The conversion preserves the active index and carry, and the pooled tranche has that same index. Actor claims may stay on both sides. A checked example starts with 20 raw cash and two questions each half owned by the actor. A half-book reservation moves 10 cash, splitting the actor’s budget of 10 into 5 active and 5 frozen. It illustrates the reservation step after shares have been acquired.

## Accounting and observations

The active budget is the actor’s aggregate claim valued at the net index, plus the single opening carry, divided down to raw units. Each frozen budget is the raw pro-rata quote for the actor’s aggregate claim in that tranche. In a book where the actor holds zero shares, its active budget is zero because carry is strictly below one raw unit. Each frozen budget is then zero as well. This permits pre-existing cash without charging its entire value against the actor’s deposits. [Portfolio potential](../Portfolio/README.md) · [Pooled frozen accounting](../PooledFrozen/README.md)

A public quote for a mature, still-active question can involve a virtual reservation. The proof bounds each such quote by the question’s actor claim at the gross-cash index, then sums those claims before the cash division. That gross pro-rata floor fits the active budget because the total actor claim fits the book weight. Frozen questions use their own tranche rows. The observed quotes all refer to the same endpoint, so this also covers a mixture of ordinary active, mature active, and already frozen quotes. [Public endpoint model](../PooledQuote/README.md)

The result assumes a single unsealed book, no external interference or fee accrual, funded well-formed active states, successful actor-owned calls, a faithfully selected maturity cohort, and public quote observations tied to the same book, holdings and clocks. Include every question in which the actor trades or holds shares. Matching those projections to a deployed transaction remains a source-correspondence obligation. A partial reservation with a nonintegral raw cut and positive remaining active actor claims is outside the new run bound. [Reservation correspondence](../PooledRun/README.md)

## Replay

Run from the repository root with native Lean 4.36.0 and solc 0.8.39. Set `LEAN` and `SOLC_039` to select the binaries.

```sh
bash formal/solidcore/inv67/Passive/replay.sh
```

The driver runs the existing settlement AST and public quote source checks against merged Solidity revision `007d38df2d`, binds the ordered positive pooled reservation, rebuilds the Lean dependencies in temporary storage, and compares ten kernel axiom reports.
