# INV-05 Incumbent value on issuance

The current book preserves or increases the net scaled cash backing each incumbent unit through a successful mint. The price comparison starts immediately after fee accrual, with positive net cash and positive incumbent units.

The catalogue’s cited fixture measures **new units** using the return from the funded `SettlementMath.mintUnits` helper. For deposit `C`, scale `S = 10⁹`, incumbent units `U`, and net cash `N`, this purchase buys `a = ⌊C × S × U / N⌋`. Consequently `C × S × U − a × N` lies in `[0, N)`. The published generated-model theorem checks the successful helper return. [Helper proof](../Inv05Proved.lean) · [Catalogue fixture](../../../../solidity/ts/tests/statoblast/invariantMath.test.ts)

At the book boundary the mint quote converts the purchased units into whole outcome shares and credits their unit value. The resulting credit `c` can be smaller than `a`. The book carries excess deposit value into fees. After that movement, net backing equals `N + ⌈c × N / U⌉`, and total units equal `U + c`. Cross multiplication gives the incumbent-value comparison on the final balances. Substituting credited units into the purchase residual adds `(a − c) × N`, so the strict upper bound requires the purchased-unit interpretation. [Current theorem](Issuance.lean) · [Mint and fee accounting](../../inv66/Inv66.lean)

## Replay

From the repository root with Bash, Python 3, Lean 4.28.0 and native solc 0.8.35 available, run:

```sh
bash formal/solidcore/inv05/Current/check.sh
```

Set `LEAN` or `SOLC` to override the executables. The checker uses the published INV-66 compiler bindings, which require its pinned Git revision, and rebuilds the two dependency modules in temporary storage. The new theorem uses the decoded mint and fee-carry transitions, assumes pre-mint cash covers the incoming fee remainder, and applies to successful executions with positive net backing. The book credits the deposit before moving dust to fee escrow. The total raw movement from the incoming remainder and mint dust is bounded by the pre-mint cash plus the deposit. The source correspondence and full-precision arithmetic assumptions are recorded in the [INV-66 proof notes](../../inv66/README.md).
