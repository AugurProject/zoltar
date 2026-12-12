# INV-67 and an untouched passive position

The catalogue bounds the actor's public redemption quotes plus all previous payouts by its own deposits at each prefix. Opening holders may share the same question with the actor. A checkpoint during the sequence may reserve opening holders' units.

`protected_position` follows active units belonging to questions outside both the actor's operations and the selected checkpoint cohorts. Their unit count stays fixed. The active net backing per unit never falls below its opening ratio. A funded mint rounds credited backing up, and a partial redemption or reservation releases scaled backing rounded down. A frozen burn leaves the active book unchanged. Positive untouched units keep the active denominator positive through every step.

Write `U` for these untouched units, `N` for opening net scaled cash, `W` for opening active weight and `S` for the cash scale. If `k*S*W < U*N`, at least `k+1` raw cash remains outside all of the actor's active public quotes. This follows by adding the active quote floor bounds over all listed questions and comparing the untouched units at the opening ratio. The pool budget separately covers all stored frozen quotes. With zero actor holdings in the opening tranches, `principal_bound` gives

    paid + observed public quotes + (k+1) ≤ opening active cash + deposits.

`deposits_only` gives the catalogue inequality whenever the protected principal covers opening active cash. `all_opening_weight_passive` derives that coverage when all opening active units belong to the untouched questions. This case allows a nonempty book, any funded opening index, any backed sub-unit carry, arbitrary admissible partial reservations and arbitrary actor ownership splits in the modeled cohorts. An opening book with zero cash uses the existing cash-conservation bound. Each run can end at any prefix.

The untouched position is the difference between total weight and the listed active questions' units. The checkpoint witness accounts for all newly reserved units in its listed cohort. A question with opening passive holdings that the actor trades on or a checkpoint moves must therefore be listed. Its passive holdings do not contribute to this position. The INV-67 zero-opening-actor-shares condition alone does not imply the principal coverage hypothesis. In particular, the remaining proof needs to follow passive shares inside mixed questions and across a partial cohort's scaled and raw floors, with enough principal preserved to cover the opening cash. The theorem supplies no last-active-unit argument when the untouched position is zero. This package does not establish full INV-67 or an executable counterexample.

## Replay

From the repository root with Lean 4.36.0 and solc 0.8.39 on PATH, run

```sh
bash formal/solidcore/inv67/PassivePrincipal/replay.sh
```

Set `LEAN` and `SOLC_039` to binary paths as needed. The replay uses the existing Passive source binder, rebuilds the imported quote and history modules, and verifies the four theorem axiom reports.
