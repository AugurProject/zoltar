# INV-02 REP grid per lot

Current-source baseline `4e35331bcc`. The following is the [catalogue](../../../../docs/reference/invariants.html#inv-02) statement.

> Let the auction REP grid be `M / gcd(M, 10,000)`. For positive commitment per lot and grid-aligned REP per lot, the protocol-floor maximum healthy price is identical for one lot and any representable multiple. An owner’s voluntary health target can introduce a separate rounding step.

## Production source

The checker verifies the SHA-256 pins for the current Solidity import closure and resolves declarations in the native compiler AST. It checks the arithmetic bodies, both `mulDiv` overloads, the `10,000` and `10^18` constants, and the inventory cap and funding paths below.

- `SecurityPoolRepairAuction.initialize` computes `repGrid = multiplier / _gcd(multiplier, BPS_DENOMINATOR)`. Its Euclidean loop replaces `(a,b)` with `(b,a % b)` until `b = 0`. `_lotFloor` quotes `requiredRepOf` with protocol-floor health and rounds the quote up to a multiple of the grid.
- `SecurityPoolRepairAuction.submitBid` requires a positive grid-aligned bid minimum. `_clear` requires a grid-aligned floor and sets the clearing REP per lot to the greater of the marginal bid minimum and that floor. Either operand is grid-aligned.
- The auction reads its inventory from clone-binding word 4, set by the fork coordinator. `open` checks it against `Constants.MAX_ATTO_REP = 11,000,000 × 10^18` and caps the ETH target. Submission records whole-lot collateral and pulls it in the same reverting transaction. At finalization the auction sends raised collateral to the coordinator. The coordinator computes unsold REP with checked subtraction and transfers sold REP to capital before installing the cohort. A successful close therefore gives `filledLots × attoRepPerLot ≤ inventoryAttoRep ≤ MAX_ATTO_REP`.
- `SecurityPoolForkCoordinator._settleBranchRepairAuction` supplies `filledLots`, `attoRepPerLot` and the auction's `lotAttoEth()` to `SecurityPoolCapitalLedger.installRepairAuctionCohort`. The ledger dispatches to `SecurityPoolCapitalRepairAuctionDelegate.install`. Installation independently checks `mulmod(repPerLot, 10000, multiplier) == 0`, multiplies REP and commitment by the lot count with checked arithmetic, and checks that capital's REP balance covers the new principal plus existing obligations before importing the cohort at the one-lot threshold.
- `maximumHealthyPriceOf` and `repBackedAmount` are file-scope functions in `SecurityPoolCommitmentIndex.sol`. For positive commitment, they apply two floor divisions in order. With REP `r`, commitment `k` and multiplier `m`, the result is `floor(floor(r × 10000 / m) × 10^18 / k)`. The current harness exposes the same inverse via `InspectableCommitmentIndex.maximumHealthyPrice`.
- `previewBid` obtains a bid's fill by subtracting two prefix counts, each clipped at the clearing lot count. `bidPosition` forwards that fill to capital. `claimBid` multiplies each stored per-lot amount by that count and transfers the share via `moveRepairAuctionShare`. A new position inherits the cohort's stored price. For an existing position, the delegate computes a fresh threshold using the combined amounts. The identical-lot theorem applies to an aggregate that has the same REP and commitment per lot.
- The voluntary target acts through `requiredRepOf`. For example, `SecurityPoolCapitalLifecycleDelegate.setHealthTarget`, `authorize` and `withdrawPrincipal` reach it through `_requiredRep`, which uses the owner's conservative price. The collateral preview also calls it using the stored target or the protocol-floor default. `requiredRepOf` rounds commitment times price up to base REP, rounds the multiplier conversion up, then rounds the health conversion up. The last conversion is exact at 100% health and can round at a higher target.

## Theorems and premises

`Inv02.Current.grid_price` is the generic price lemma. It takes positive lot count `n`, positive `k` and `m`, and `r` divisible by `m / gcd(m, 10000)`, with bounds on the scaled first quotient and the common price. The imported `Inv02Grid.lean` proves grid alignment makes the first division exact and cancels the scale factor from the second floor quotient.

`Inv02.Current.funded_winner_grid_price` is the production corollary. It takes positive per-lot commitment and multiplier, a grid-aligned clearing REP amount, and a positive winning fill computed from the bid's two clipped prefixes. From the sold-REP bound and the opening cap it proves `n × r ≤ MAX_ATTO_REP`. The scaled first quotient is at most `MAX_ATTO_REP × 10,000`, and the scaled final quotient is at most `MAX_ATTO_REP × 10,000 × 10^18`. Lean checks that both bounds are below `2^256`. The unscaled first quotient is bounded by the scaled one, and grid alignment makes the two final quotients equal. The corollary thus derives the two representability premises of the generic lemma. The checker enforces the corollary's Lean axiom audit, which lists only `propext` and `Quot.sound`.

The source supplies word-sized input values. The REP product fits by the inventory bound, and the commitment product is bounded by the engine's `uint128` ETH target check since a winner's fill is at most the clearing lot count. Each `Math.mulDiv` uses full-precision multiplication. The zero-commitment sentinel is outside the catalogue clause.

`Inv02.Current.voluntary_target` checks the same price `10^18` and multiplier `20,000` at commitment `1` and `2`. Protocol-floor health `10,000` requires REP `2` and `4`. Health `11,000` requires REP `3` and `5` because its last ceilings are over `2.2` and `4.4`. All four quotes have positive denominators, satisfy the price and health guards, and have representable intermediates and results. `voluntary_target_subadditive` proves the strict inequality for this witness.

The proof models the pinned `Math.mulDiv` implementations by their quotient specifications. The checker binds the source and checks concrete compiled arithmetic on the index clone. The trusted boundary includes the library's assembly, the compiler and EVM semantics, and the production Euclidean loop. The funded-winner conclusion applies to successful settlement with the stated source bindings. The voluntary-target fixture establishes the existential target clause through the deployed quote entry point.

## Run

From the repository root, with Python 3, Lean 4.36.0, native solc 0.8.39 and Osaka-capable Anvil (checked with 1.5.1), run the checker below.

```bash
bash formal/solidcore/inv02/Current/check.sh
```

Set `ANVIL` if it is outside PATH and the repository's `node_modules/.bin`. The checker rebuilds the two Lean files from source in a temporary directory, compiles pinned Solidity with native solc, and deploys the current unmodified `CommitmentIndexHarness` to an ephemeral local Anvil chain. For the production AST, it adjusts imported OpenOracle exact pragmas in memory as in the repository's main compiler pass and resolves the vendor import prefix by remapping. The harness deploys and initializes its index clone. The checker exercises multiple grid sizes and counts, a wide-product case, arithmetic for a partially filled bid in a clearing at the inventory cap, and the protocol-floor and voluntary quote pairs on the clone. All build output and chain logs stay in the temporary directory.

The generated-model refinement now follows that same inspection harness through
`maximumHealthyPriceOf` and `repBackedAmount`. `Inv02MainPatterns` checks every
statement and binding in both helpers and the wrapper; `Inv02MainRun` proves their
execution, including both floor divisions and restoration of the caller's frame.
`Inv02MainBindings.publicPrice` connects that execution to the checked public call.
`Inv02Proved.gridPrice` and `cappedGridPrice` retain their grid, input and quotient
bounds and their recursive axiom audits. The unrestricted overflow counterexample
and voluntary-target quotes also remain required. The former production-getter
binding is historical and is not selected by this current entrypoint.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-index
```

Here `$MODELS` contains the checked main models from `check_contracts.py`, including
`InspectableCommitmentIndex`, and `$SOLIDCORE` is the pinned e35dfa4 checkout. This
adds the source-interpreter refinement; the source/Lean/Anvil replay above still
checks the current production bindings and compiled arithmetic.
