# Passive principal in mixed and frozen questions

[INV-67](../../../../docs/reference/invariants.html#inv-67) requires cumulative withdrawals plus the public redemption value of every remaining position to stay within the actor's deposits at every prefix. Opening passive holders can share the questions the actor trades on. A checkpoint in a modeled call can move any selected cohort to a pooled frozen tranche.

For a question with `u` units, supply `s` and actor holdings `h`, the amount excluded from the actor's unit claim is `u − floor(h*u/s)`, using the source's empty-question convention. This is the complement of the actor's single aggregate floor. Individual passive holders do not need to be identified. `mint_passive` and `burn_passive` show that this complement cannot shrink under the actor's own mint or redemption. The actor can own any fraction of the question. Other questions keep their units.

Fix a whole-raw-cash principal `k` for each listed question ID. With active net scaled cash `N`, weight `W`, scale `S` and excluded units `P`, the initial certificate for a nonzero principal is `k*S*W ≤ P*N` with `W > 0`. The amount stays attached to its question. Funded ordinary steps preserve the certificate since backing per surviving unit cannot fall. At a pooled freeze, let `u` be the cohort units and `C` its transferred raw cash. The transfer satisfies `u*N < (C+1)*S*W` for a partial or whole release. The actor's frozen budget rounds down at the new raw price. Combining these inequalities shows that the new tranche's cash covers its entire actor budget plus all certified principal from the cohort. The history proof credits this principal at transfer. Later frozen burns cannot spend more than the remaining actor budget.

At every prefix, `principal_bound` proves

    paid + observed public quotes + total certified opening principal ≤ opening active cash + deposits.

Opening frozen actor holdings must be zero. The public endpoint includes active, mature-but-unreserved and stored frozen reads. The proof allows arbitrary partitions, rounding at every later cut, mixed ownership in both surviving and reserved questions, and complete releases including the last active units.

`whole_raw_opening` proves the literal deposits-only inequality when the actor starts empty, the book has positive weight, all opening active units are listed, opening carry is zero, and each opening question's share of net cash is an integer raw amount. The opening index itself can be fractional. These conditions concern only the opening state.

The catalogue also allows fractional opening entitlements. In that case the sum of individual whole-raw principal floors can omit collateral shared fractionally across questions. Opening carry can also contribute raw cash that the net-index certificate cannot assign. Closing full INV-67 still requires a history argument that covers these fractions through later cohort transfers, their escrow movements and the last payout. The source-bound funded-run proof here supplies no general attribution of those fractions.

## Replay

From the repository root with Lean 4.36.0 and solc 0.8.39 on PATH, run

```sh
bash formal/solidcore/inv67/MixedPrincipal/replay.sh
```

The `LEAN` and `SOLC_039` environment variables can specify explicit binary paths. The script runs the existing source binder and compiles the imported models before checking the nine axiom reports.
