# INV-67 frozen complete-set accounting

For any well-formed dedicated frozen tranche, the holder’s cumulative raw
withdrawals plus the current raw quote for all remaining shares are at most
the opening raw quote. `finite_withdrawal_bound` applies at every finite
prefix and preserves the number of shares held outside the actor’s position.
A run includes partial and final complete-set burns, including burns that
round to zero units or zero cash. An already-frozen zero burn represents a
checkpoint stutter.

The opening entitlement is computed by converting the holder’s attoshares to
claim units, then quoting those units against frozen cash with zero carry.
Both conversions use the source’s floor arithmetic and its full-release
branch. After a partial burn, the unchanged outside shares retain at least
their previous ceiling allocation of claim units. The actor’s remaining quote
units plus the burned units therefore fit within its previous quote units.
INV-07 supplies the partial frozen cash backing inequality. Applying the same
floor and ceiling allocation argument at that layer bounds the payout plus
the remaining raw quote. A full unit release pays all frozen cash, with zero
quote remaining.

`withdraw_source` identifies the INV-07 cash and tranche update with the helper
used by Maturity. `burn_source` checks the resulting payout and tranche,
supply and holder updates. `quote_source` identifies Maturity’s holder quote
with that same INV-07 cash formula. The binder verifies the frozen source-book guard and
quote route at main `4e35331bccf864d51559617cd82986ab517b20bc`, then runs the
inherited Maturity, INV-67 and typed INV-66 bindings for ordinary complete-set
routing, quote early returns, burn writes and reservation. The successful-call
projection uses the floor specification of full-width multiplication and division.

`reservation_outputs` identifies Maturity’s funded reservation with INV-07’s
reservation outputs. It equates the tranche’s cash and units and the residual
active cash, weight, gross fee escrow and carry, while supply and holder shares
stay fixed. `reserved_withdrawal_bound` uses that reserved cash and those units
to obtain the opening entitlement directly. `matured_withdrawal_bound`
starts the run at Maturity’s checkpoint with a well-formed live account, a
positive unit count and a book clock strictly past both finality thresholds.

## Remaining premises for catalogue-wide accounting

- The opening tranche backs one question and its units equal the question’s
  units. The holder’s shares fit within supply, zero supply implies zero
  units, and zero units imply zero cash. The source projection assumes
  successful ordinary complete-set calls with representable operands, matching
  share-token balances, and the same dedicated source tranche at each boundary.
- Outside ownership and the tranche are fixed except for the holder’s burns.
  Combining the bound across several independent tranches requires consistent
  ownership and tranche identity, and counting each payout and quote once.
  A pooled maturity freeze can place multiple questions in one tranche and
  requires a separate aggregate allocation argument.
- A deposits-only result needs a budget across reservation that covers both
  the new frozen quote and the residual active portfolio, including the
  rounding and carry changes at reservation. Matching reservation outputs
  supplies the amounts for that argument. The threshold for maturity,
  reachability from the relevant opening, and applicability of the funded,
  zero-fee ordinary route remain premises of that composition.

## Focused check

From the repository root, use Bash, Python 3, Lean 4.36.0 and native Solidity
0.8.39+commit.ce47f2c8. The checker verifies source pins, rebuilds the proof
dependencies in scratch space and audits the exported theorem axioms.

```sh
LEAN=lean SOLC_039=solc bash formal/solidcore/inv67/Frozen/check.sh
```
