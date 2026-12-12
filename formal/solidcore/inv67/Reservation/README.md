# INV-67 zero-burn reservation

A caller with no holdings in a scheduled question can call that ledger's
`redeemCompleteSet(0)`. The operational entry point checkpoints that ledger
before the token burn. The token burn subtracts zero from balances (main's
ERC-1155 keeps no per-token supply), and the ledger returns zero before calling
settlement redemption.
At a book clock strictly past both the nonzero deadline and the book's minimum
cutoff, the first checkpoint reserves the whole positive-unit question.
The post-burn scheduled refresh checkpoints the same question again, now
with a frozen claim, and leaves the reservation intact.

The source binder checks those clauses against the pinned Solidity baseline
and reuses the maturity binder for question routing, scheduling, and release.
The proof applies the two checkpoints in order and removes the selected
question from the active portfolio. Its original units and supply accompany
the frozen cash. The remaining questions keep their units, supply, and holdings.
The raw reservation moves cash from the shared book to the frozen claim.
For a non-last funded reservation, the fractional part of the scaled release
joins active carry and any whole carry unit moves into gross fee escrow.
An empty active book clears carry and resets its funding target. The model
counts gross escrow before fee collection, including fees already swept to
capital. That cash stays outside the actor's settlement value.

## Reservation-adjusted bound

`finite_redemption_bound` covers finite runs of ordinary Portfolio steps
and these zero burns. In raw units it proves

```text
withdrawals + remaining quotes ≤ deposits + floor((opening potential + r) / scale)
```

Here `r` is the accumulated scaled charge for reservations. Each non-last
reservation adds the release's fractional dust and one scaled unit if the
scaled proportional release rounded down. The proof uses the exact net cash
loss and carry equations for the funded release. Removing a zero-holding
question preserves aggregate actor claim units. The remaining net cash is
the proportional residual rounded up, which can increase the actor's scaled
value by at most one scaled unit. A last reservation of a zero-holding
question clears the active potential and has zero charge. The frozen quote
contribution is zero throughout the modeled run.

`opening_allowance_of_charge` gives the original whole-unit bound whenever
the opening potential's remainder plus `r` is strictly below `scale`.
In particular, exact scaled releases with no raw-unit dust add zero charge.

## Conditions

The result starts from supplied well-formed accounting states. It assumes
successful calls on one operational, unforked, unsealed book with representable
operands, correct question and clock metadata, funded releases, and zero fee
accrual over the modeled calls. Capital checkpointing introduces no
top-up or another accounting change beyond the modeled settlement projection.
Ordinary steps must meet the real mint and live redemption gates at their
actual clocks. The active quotes are the source quotes when actor-held active
questions remain non-mature and fees do not change the quote. The proof takes
well-formedness at each boundary and the correspondence of successive metadata
views to the same deployment as trace assumptions.

The reservation theorem supplies a sufficient opening allowance. Applying a
deposits-only result to a prefunded production history still requires
establishing its opening and rounding premises.
Actor-held frozen positions, reporting and resolution fees inside the run,
other runoff paths, and reachability of scheduled openings remain separate
obligations for the catalogue entry.

## Focused check

```sh
bash formal/solidcore/inv67/Reservation/check.sh
```

Use Lean 4.36.0 and native Solidity 0.8.39+commit.ce47f2c8, with optional
`LEAN` and `SOLC_039` executable overrides. The check compiles the current
dependencies in scratch space, verifies source bindings and the six theorem axiom reports.
