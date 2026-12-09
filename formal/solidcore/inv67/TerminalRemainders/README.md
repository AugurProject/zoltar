# Exact INV-67 criterion for partial quotes

At a funded accounting endpoint with positive active weight, suppose every question's individual actor claim falls short of that weight. A zero claim is allowed. The sum of prior withdrawals and all current individual quotes is within deposits **if and only if**

    (opening net cash + carry already paid) × W
      ≤ (actual passive releases + mint and redemption dust) × W
        + outside units × N
        + sum of ((individual claimed units × N) mod (S × W)).

Here `W` is closing active weight, `N` is closing net scaled cash and `S = 10⁹` is the cash scale. The receipt quantities are measured in scaled cash at their actual pre-write prices. Each question contributes `floor(held × question units / supply)` claimed units under the source convention. Outside units are `W` less the sum of those claims. They include passive units inside mixed-ownership questions and any unlisted weight. [Catalogue](../../../../docs/reference/invariants.html#inv-67) · [Lean theorems](Terminal.lean)

Each partial quote is the raw floor of `claimed units × N / (S × W)`. Summing the Euclidean division identities for the actual individual claims retains every row's remainder. If `Q` is the sum of those quotes and `C` is active raw cash, the exact identity is

    (C − Q) × S × W
      = closing carry × W + outside units × N
        + sum of the individual remainders.

The realized history balances excluded escrow, frozen cash, carry, and active cash exactly. Combining these balances cancels closing carry and gives the displayed equivalence. The criterion remains exact even when per-question flooring leaves multiple raw units outside the combined public quotes. At endpoints that pay all active cash, including a positive last-unit claim, the existing whole-cash equivalence applies. [Realized receipt accounting](../RealizedPrincipal/README.md)

`run_partial_iff` extracts actual receipt totals from every `Reservation.Run` and proves the equivalence. `actual_book_iff` uses an independently supplied well-formed closing portfolio, so a public-call proof can substitute actual actor holdings after beneficiary purchases. The arithmetic requires equal closing cash and carry with the receipt history. `ActualClaims.exact_reads` proves that the successful active and frozen reads sum to this actual portfolio's aggregate quote. `ActualClaims.public_partial_iff` applies the equivalence to the observed raw public amounts for any admitted prefix, including directed purchases that gifted the shares to another beneficiary. It derives well-formedness of the actual rows from the upper position while retaining the actual held balance in each individual claim. [Public proof](ActualClaims.lean) `actual_book_balance` gives the underlying addition identity without any natural-number truncation of a signed surplus.

This package identifies the exact condition at every partial-quote prefix. Whether every reachable nonintegral child-book history satisfies the condition remains open.

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.39, run

```sh
bash formal/solidcore/inv67/TerminalRemainders/replay.sh
```

Set `LEAN` and `SOLC_039` to executable paths as needed. The replay verifies the Solidity source baseline, replays the public reservation and escrow correspondence, rebuilds and checks the realized-history proof, and verifies all ten terminal and public axiom reports.
