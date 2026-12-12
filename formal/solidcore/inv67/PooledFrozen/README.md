# INV-67 shared frozen tranche accounting

For any finite sequence of the actor’s ordinary complete-set burns against
one shared frozen tranche, cumulative raw cash paid plus the sum of the raw
quotes for the actor’s remaining shares is at most

```text
floor(sum of opening actor claim units × opening frozen cash / opening tranche units)
```

Each question contributes `floor(held shares × question units / outcome supply)`
actor claim units. Both the individual cash quotes and the opening budget use
the tranche’s actual raw cash and scaled units. Empty supply and empty tranche
denominators contribute zero under the well-formedness conditions. The budget
itself is at most opening frozen cash.

The Portfolio outside-allocation argument uses `Inv67.residual` at the
question layer. A burn keeps outside shares fixed and their ceiling allocation
of question units weakly increases. Consequently the units burned plus the
actor’s remaining claim units fit within its old claim units. The other
questions keep their units, supply and holdings, so the inequality also holds
for the sum of actor claim units. Any unlisted tranche units are preserved.
At the cash layer, INV-07’s partial release gives the backing inequality
needed to apply `Inv67.residual` again, now to outside tranche units.
A zero-unit burn leaves the tranche intact. A positive all-unit burn pays
all cash and can occur only when the actor’s aggregate claim covers the
entire tranche and the remaining aggregate claim is zero.

`Run.accounting` bounds payouts plus the single quote for the aggregate
remaining claim. `quotes_le_budget` bounds the sum of the individually
floored cash quotes by that aggregate quote. In particular, the opening sum
of individual cash quotes can be smaller than the opening aggregate budget.
`finite_withdrawal_bound` combines the inequalities at any finite prefix.

## Source correspondence

The source binder checks the pooled reservation and reuses the Frozen,
Maturity, INV-67 and typed INV-66 bindings for source at
main `4e35331bccf864d51559617cd82986ab517b20bc`. In
`SecurityPoolSettlementBook._freezeMatured` the maturity prefix difference
supplies the units for a single call to `_reserveClaim`, which stores the
cash returned by `_releaseUnits` and the reserved units in one `FrozenBook`.
The deadline history lookup in `SecurityPoolSettlementState._frozenBookId`
allows distinct questions to resolve to that same entry, subject to explicit
frozen book IDs taking precedence.

`quote_source` identifies the question-local share conversion used by
`_quoteRedemption`. The resulting scaled claim units feed
`cashForUnits(frozen.cashAttoEth, frozen.units, 0, unitsBurned)`.
`burn_source` identifies the same release and the tranche cash and unit
debits in `redeem`, as well as the separate debits of question units and
outcome supply. Actor holdings follow the ordinary complete-set token burn.
The externally returned descaled unit count is separate from the scaled units
used throughout the proof.

## Composition conditions

- At entry, identify the actual frozen book ID, source book and stored
  cash/units. Match each distinct question and its units, outcome supply
  and actor holdings to the selected source state. Their total units must
  fit the tranche, with any unlisted positions carrying no counted actor
  claim. Deriving that fit for the pooled maturity prefix and history cohort
  remains a separate source invariant.
- Each modeled step must project a successful ordinary complete-set burn
  with valid ownership, representable arithmetic and the same frozen
  source-book route. Between steps the representation allows only the
  modeled burns, with fixed outside share ownership and tranche membership.
  Other claim routes or actors’ actions would need corresponding transitions
  and preservation proofs.
- A deposits-only result must fund the pooled opening budget and residual
  active portfolio together across reservation using the actual cash, carry
  and rounding effects. Summing results across tranches also requires unique
  attribution of payouts, claims and opening cash.

## Focused validation

The checker uses Python 3, Lean 4.36.0 and native Solidity
0.8.39+commit.ce47f2c8. It checks current source correspondence, rebuilds
Lean dependencies from source in scratch space and audits the exported
theorem axioms.

```sh
LEAN=lean SOLC_039=solc bash formal/solidcore/inv67/PooledFrozen/check.sh
```
