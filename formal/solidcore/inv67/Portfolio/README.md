# INV-67 · One actor across questions in a shared book

`no_profit_zero_holdings` bounds cumulative raw withdrawals plus the sum of
the actor's current per-question redemption quotes by cumulative raw book
deposits. The opening holdings must be zero in every tracked question.
Opening carry may be nonzero. Each `Run.snoc` extends a run from the same
opening state, so the bound applies at every prefix, including the empty
prefix and a prefix ending with the last book release.

## Accounting and opening allowance

The model fixes one book and a list of distinct question IDs. Each entry
records the selected book's scaled question units, outcome supply, and actor
holdings. Include every question the actor holds or trades during the run,
with zero entries for questions that start empty. A step updates only its
selected entry, together with the common book cash, escrow, units, and fee
remainder. `Step.keeps_unlisted_weight` proves that any book units outside
the listed questions remain unchanged.

For each question, the actor's claim is
`floor(held × questionUnits / supply)`, with a zero claim for empty supply.
Sum those claims before applying the common net-cash index to obtain
`Book.value`, a scaled value. The proof adds the book's fractional fee
remainder once to obtain `Book.potential`. At each layer, the whole-unit
complement of the actor's floor is the outside position's ceiling. The
ordinary mint and burn formulas leave at least as many units in that
outside position and weakly increase the index of the surviving book
units. The final release instead pays all raw book cash and clears the
remainder, so it spends the carry already included in the potential.
Raw cash moved to fee escrow stays outside the potential.

`question_quote_source` identifies each addend of `Book.aggregateQuote`
with the ordinary source quote for the held shares of that question.
Each quote uses the same book state. `aggregate_quote_bound` bounds their
sum by the scaled potential after converting the sum to scaled units.
A positive last-book quote can occur for at most one question. At that
point every other question's claim is zero.

`finite_redemption_bound` allows arbitrary valid opening holdings with
the following sufficient whole-raw-unit allowance:

```text
openingAllowance = floor((openingValue + openingCarry) / scale)
```

The scaled bound is
`(withdrawals + aggregateQuote) × scale ≤ deposits × scale + openingPotential`.
The left side counts whole raw units, so dividing down gives the displayed
allowance. This is the least integer budget that follows from that scaled
inequality alone. Particular opening states can admit smaller budgets.
Using only the floored net value can give too small an allowance.
The checked inherited example has a zero raw net value and a one-unit
last-book quote. With zero opening holdings the opening potential is only
the fractional remainder and the allowance is zero.

## Source boundary

The constructors call INV-67's `afterMint` and `afterBurn` on a projection
of the same book and the selected question. They reuse the INV-66
settlement arithmetic checked by the existing source binders.
These transitions represent successful `SecurityPoolSettlementBook.mint`
and unsealed, unfrozen, non-mature `redeem` calls at an unchanged
accounting clock. At each boundary the book is funded at its supplied
target, using INV-67's cross-multiplied equivalent to `requiredCash`.
The last release resets the target to 1:1, and an empty-book mint
allows a target at most 1:1, including the canonical source target.

This is a successful-call accounting projection. It assumes
representable inputs, authenticated holdings, and no changes from other
actors, transfers, fee accrual, fork, or seal during the run. Mature
reservations, frozen claims, and underfunded runoff require different
transitions. The checked examples establish arithmetic runs from their
given opening states. Solidity reachability of opening states is separate.

## Focused check with cached inputs

From the repository root, use Lean 4.36.0 and set `INV67_CACHE` to a
directory containing the checked `Inv66Source.olean` and `Inv66.olean`
for the parent INV-67 source baseline. Compile into scratch space.

```sh
set -eu
proof_root="$PWD/formal/solidcore/inv67"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cp "$INV67_CACHE/Inv66Source.olean" "$INV67_CACHE/Inv66.olean" "$work/"
mkdir "$work/Portfolio"
export LEAN_PATH="$work"
lean -DwarningAsError=true --root="$proof_root" -o "$work/Inv67.olean" "$proof_root/Inv67.lean"
for module in Model Proof Examples; do
  lean -DwarningAsError=true --root="$proof_root" \
    -o "$work/Portfolio/$module.olean" "$proof_root/Portfolio/$module.lean"
done
```

The axiom reports should contain only standard Lean axioms.
`Examples.lean` checks a two-question sequence that empties one question
first, then closes the book with a carry-bearing release. It also checks
a zero-holdings prefix with inherited fractional carry and the opening
allowance for a fully owned book.
