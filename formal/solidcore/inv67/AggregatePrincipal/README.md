# INV-67 across passive reservations

For a canonical unsealed origin book, `origin_opening` proves that cumulative withdrawals plus the public redemption value of all remaining holdings stay within the actor's deposits at every prefix of the funded accounting history. It combines the origin writer induction with the mint, redemption and dedicated-reservation history on the **same opening cash, weight and carry**. The actor starts with zero active holdings. The reservation model requires zero actor holdings in frozen questions, which the scheduled-question reduction establishes for the admitted operations. The proof covers mixed ownership, fractional raw-cash entitlements, nonzero opening carry, multiple passive reservations, and the last active unit. [Catalogue](../../../../docs/reference/invariants.html#inv-67) · [Origin book writers](../OriginIndex/README.md) · [Admitted public calls](../ScheduledClaims/README.md)

## Where the opening collateral goes

The proof counts actual cash in both fee escrow and the dedicated frozen entries, including their opening balances. For a proper cut of `u` units at current net scaled cash `n` and weight `w`, the released amount is `v = floor(u*n/w)` scaled units. The frozen entry receives its raw quotient. The remainder enters carry, and every whole unit produced there enters fee escrow. Consequently, the change in

    (fee escrow + frozen cash) × scale + current carry

covers the entire scaled release. A whole passive reservation moves the book's cash to the frozen entry and clears carry. An ordinary mint or nonlast redemption can only increase the same balance. At a last active redemption the proof closes the opening principal against escrow and frozen cash before the actor receives the carry.

At opening let `N` be net scaled cash, `W` the unit weight and `S = 10⁹` the scale. An ordinary actor operation preserves or increases the aggregate units excluded from its claims, including shares it holds beside passive holders on the same question. A passive cut removes at most its own unit weight from that aggregate. While the active book remains nonempty, its net backing per unit is at least the opening rate. Every selected row therefore releases at least `floor(u*N/W)` scaled units. Adding these amounts, the active passive allocation, opening carry, escrow and tranche cash avoids separately rounding passive principal to whole raw units per question.

## Other opening indices

For the new frozen rows at a prefix, let `D = Σ ((u*N) mod W)`, summing over their actual weights. With positive opening weight the following are sufficient for the deposits-only bound.

- **All exits** are covered when `D < W`. This includes a single arbitrary cut and any number of cuts whose opening entitlements are integral in **scaled** units. A positive or zero integer opening net index satisfies the latter condition for all cut weights. The unsealed origin-book writer history gives index one.
- **A prefix with surviving opening units** is covered when the sum of removed weights is below `W` and `D < S*W`. Positive passive units prevent any actor claim from taking the last active payout. The unquoted active cash then covers both their net allocation and the entire current carry. The strict inequality and whole-raw payouts yield the deposits-only bound. At most `S` cuts suffice for this case regardless of the opening index.
- A zero-weight opening uses the existing zero-opening-cash result.

The general catalogue also permits child books. The origin-book argument alone does not establish an integral opening index for them. The remainder tests provide sufficient conditions on a child's actual frozen rows. An arbitrary nonintegral opening and an unrestricted series of inexact passive cuts can fall outside both tests. This package establishes no universal deposits-only conclusion for those histories.

`Reservation.Run` supplies the source-projected active accounting steps and well-formed states. The public-call application separately identifies actual actor balances (or their upper position under gifts), the fee-free funded steps, zero-held frozen rows and the ordinary quote branch for every positive holding. The additionally imported origin-book history identifies the writers that can precede the opening. [Reservation projection](../Reservation/Proof.lean) · [Scheduled question reduction](../ScheduledClaims/Selection.lean)

## Replay

From the repository root with Lean 4.36.0 and native solc 0.8.39 on PATH, run

```sh
bash formal/solidcore/inv67/AggregatePrincipal/replay.sh
```

Set `LEAN` and `SOLC_039` to explicit binary paths as needed. The replay verifies the origin source baseline, runs the existing settlement binder, rebuilds the mixed-position and origin-history imports, and compares all six endpoint axiom reports.
