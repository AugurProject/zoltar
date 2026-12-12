# INV-05 Incumbent value on issuance

The revised catalogue at `3336e80613` distinguishes a purchase against positive opening units and net cash from issuance against zero opening units. The Lean theorem `Inv05.Current.catalogue` covers both for arbitrary opening cash and fee remainder. Its positive branch also identifies the residual with the exact modulus. [Catalogue revision](https://github.com/AugurProject/zoltar/blob/3336e80613/docs/reference/invariants.html#inv-05)

The current book preserves or increases the net scaled cash backing each incumbent unit through a successful mint. The price comparison starts immediately after fee accrual, with positive net cash and positive incumbent units.

The catalogue’s cited fixture measures **new units** using the return from the funded `SettlementMath.mintUnits` helper. For deposit `C`, scale `S = 10⁹`, incumbent units `U`, and net cash `N`, this purchase buys `a = ⌊C × S × U / N⌋`. Consequently `C × S × U − a × N` lies in `[0, N)`. The published generated-model theorem checks the successful helper return. [Helper proof](../Inv05Proved.lean) · [Catalogue fixture](../../../../solidity/ts/tests/statoblast/invariantMath.test.ts)

At the book boundary the mint quote converts the purchased units into whole outcome shares and credits their unit value. The resulting credit `c` can be smaller than `a`. The book carries excess deposit value into fees. After that movement, net backing equals `N + ⌈c × N / U⌉`, and total units equal `U + c`. Cross multiplication gives the incumbent-value comparison on the final balances. Substituting credited units into the purchase residual adds `(a − c) × N`, so the strict upper bound requires the purchased-unit interpretation. [Current theorem](Issuance.lean) · [Mint and fee accounting](../../inv66/Inv66.lean)

## First issuance

At a fresh book's opening, `createBook` increments `lastBookId` and sets the funding target to `1:1`. The proof projects Solidity's zero defaults for cash, units, and fee remainder at the unused mapping key. The source binding checks the creation and fee-mode initialization writes, which leave those fields at their defaults, and the pricing expressions that read them. Freshness of the allocated key is the storage assumption for this projection. [Source binding](bind-opening.py)

Issue #1873 records the earlier wording, which imposed the strict bound at a zero-net opening. The revised clause limits that bound to positive openings.

The two ceiling operations in `requiredCash` give zero, so the opening book passes the cash-funding check. The Lean calculation holds for every natural deposit. For a Solidity mint that reaches bootstrap pricing, the zero-unit branch buys `C × S` units. At this opening, the amount guards require `C > 0`, `C < 2¹²⁸`, and `C × S < 2¹²⁸`. A zero deposit fails the first guard. The first deposit to fail the scaled-unit guard is `⌈2¹²⁸ / S⌉`. With `U = N = 0`, the purchase residual is zero and its strict upper bound would require `0 < 0`. There are no incumbent units to price at the opening. The incumbent-value comparison and strict residual bound apply with `U > 0` and `N > 0`. [First-issuance theorem](FirstIssuance.lean) · [Issue #1873](https://github.com/AugurProject/zoltar/issues/1873)

## Replay

From the repository root with Bash, Python 3, Lean 4.36.0 and native solc 0.8.35 available, run:

```sh
bash formal/solidcore/inv05/Current/check.sh
```

Set `LEAN` or `SOLC` to override the executables. The checker gives the published INV-66 binder its historical catalogue file and the current checkout’s Solidity directory. It verifies all twelve compiler inputs against the binder’s Git pin, runs native solc on those inputs, checks the opening expressions, and kernel-checks the issuance, revised catalogue, and fresh-opening theorems. The incumbent theorem assumes pre-mint cash covers the incoming fee remainder. The book credits the deposit before moving dust to fee escrow, and the total raw movement from the incoming remainder and mint dust is bounded by the pre-mint cash plus the deposit. The first-issuance theorem covers the opening funding check and helper arithmetic. The source correspondence and full-precision arithmetic assumptions are recorded in the [INV-66 proof notes](../../inv66/README.md).
