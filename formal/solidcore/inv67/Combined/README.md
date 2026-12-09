# INV-67 · Active cash and dedicated frozen tranches

`deposits_of_zero_opening_cash` bounds cumulative raw payouts plus the sum of
the actor's current raw active and frozen quotes by cumulative cash credited
through deposits. Its opening conditions are zero active cash and zero actor
shares in every opening frozen tranche. Opening escrow and opening dedicated
frozen cash may be positive. The theorem applies at every finite prefix,
including prefixes ending at a reservation or partway through frozen burns.

`Run` interleaves ordinary funded portfolio steps, matured question-specific
reservations and positive complete-set burns against a selected dedicated
tranche. A reservation removes the active question and inserts a fresh
tranche with the checkpoint's cash, units, supply and actor holdings. The
same checkpoint sets the residual active book. A frozen burn updates only
its selected tranche. The proof preserves unique tranche IDs and unique
question IDs across the active and frozen lists. The supplied active
well-formedness at each boundary includes the funding target, carry backing
and the cap on tracked question units. Frozen validity and ownership
disjointness follow from the opening state and the transition rules.

Every transition conserves active cash, escrow and tranche cash after
accounting for its raw deposit and payout. The proof uses the funded mint
and release identities, the full-book release case, and the frozen burn
formula with its payout cap. The deposits ledger bounds the active quote
sum. Each frozen quote is bounded by the cash of its own tranche. Escrow and
cash in tranches where the actor has no shares stay excluded from the actor's
budget. The excluded total is monotone, so it covers the opening book cash
under the theorem's opening conditions.

## Scope

This is a successful-call accounting projection of one operational,
unsealed source book, using the existing source-bound formulas and their
zero fee-accrual and funded-release conditions. The trace supplies the
question selection, maturity inputs, fresh tranche ID and active validity
where required. A reservation followed by a burn can represent the two
accounting changes of a single mature redemption. The proof concerns raw
quotes at the projected state. Applying it to public quotes requires
matching the ordinary active quote branches and projecting any
quote-time maturity checkpoints that would change the backing route.
Contract-wide reachability, fee-changing calls, share transfers, and
winning-outcome-only claims are outside the projection.

Positive opening active cash remains outside the deposits-only corollary,
including when the actor starts with zero shares. An opening frozen tranche
with actor shares would require an opening allowance. Pooled maturity
batches from `_freezeMatured` require shared-tranche accounting across
questions and are outside the dedicated ownership invariant.

Run `LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash check.sh` from this
directory. The check builds the source-bound dependencies in a temporary
directory with Lean 4.36.0 and verifies the reported theorem axioms.
