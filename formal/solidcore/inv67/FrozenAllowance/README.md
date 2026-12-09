# INV-67 · Opening frozen quote allowance

For any finite `Combined.Run`, `Run.deposits_of_zero_opening_cash` bounds
cumulative raw payouts plus the final aggregate raw quote by deposits plus
the **sum of the actor's opening raw frozen quotes**, one per dedicated
tranche. The theorem requires zero opening active cash. Opening escrow,
frozen cash, and frozen actor holdings may all be positive.

`Run.opening_allowance` adds opening active cash as a separate budget term
when it is positive. `Run.allowance_balance` gives the exact balance. Its
left side includes payouts, the final quote, the final active cash left
after subtracting the active aggregate quote, and the growth in excluded
cash. Its right side is deposits plus the opening frozen quote sum plus
opening active cash.

Excluded cash is active escrow plus each tranche's dedicated cash less
the actor's current quote. Each quote is backed by its own tranche.
`Frozen.burn_bound` bounds the payout plus the remaining quote by the
prior quote, while the exact tranche cash identity deducts only the
payout. Hence the selected tranche's unquoted cash can only grow.
Untouched tranches keep their contributions. Reservations add the new
tranche's unquoted cash and preserve or increase escrow. Ordinary steps
keep all frozen contributions fixed and preserve or increase escrow
independently.

The premises are those of `Combined.Run`. The opening book must be valid,
including unique question IDs across the active and frozen lists, unique
tranche IDs, and well-formed dedicated snapshots with recorded frozen
cash. Each step supplies the resulting active book's well-formedness.
Reservations supply the selected question, a fresh tranche ID, the matching
active account and valid maturity inputs, and positive selected units.
Frozen burns are against the selected tranche and limited to the actor's
held shares. The result uses the existing funded, zero fee-accrual
accounting projection for a single source book. Public-call applications
need to justify the projection, including any quote-time checkpoint that
changes the backing route. Pooled maturity batches, winning-outcome-only
claims, and share transfers lie outside this trace model.

Run the focused checker with Lean 4.36.0 and Solidity 0.8.39.

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash check.sh
```

The checker rebuilds the source-bound imports in a temporary directory
and audits the axioms of the allowance theorems.
