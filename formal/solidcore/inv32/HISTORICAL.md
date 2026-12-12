# Historical trading modules

These modules bind the `TwoWayConstantProductMath` quote bodies from before #1864
(two return values, net-input floor and Newton inverse). On main (4e35331bcc, solc
0.8.39) `quoteExactInput` and `quoteExactOutput` return one word, apply a fee factor and
fall back to a binary search over `_canBuy` / `_scaledProduct`. The `native_decide`
body bindings therefore fail against main's generated harness. The modules are kept as
evidence for the earlier pinned replays only and do not cover main:

- `Inv32CoreBodies`, `Inv32ExactForward`, `Inv32ExactInverse`
- `Inv32ForwardSteps`, `Inv32ForwardBody`, `Inv32ForwardCall`
- `Inv32InverseSteps`, `Inv32InverseBody`, `Inv32InverseCall`, `Inv32InverseSound`
- `Inv32TradingLinks`, `Inv32Wrapper`, `Inv32WrapperExec`, `Inv32Observed`, `Inv32Proved`
- `inv33/Inv33Proved`, `inv34/Inv34Proved`, `inv37/Inv37Swap`, `inv37/Inv37Backing`
  (`swapBacking`), `pair/Inv37PairGuard` (`swapBackingAtCheck`)

Main's quotes are modelled by `Inv32.quoteExactInput` / `Inv32.quoteExactOutput` in
`Inv32Source`. INV-33, INV-34 and INV-37 swap backing are proved over that model in
`inv33/Inv33Main`, `inv37/Inv37SwapMain` and `pair/Inv37PairMain`. Each also has a
`…_of_refinement` form for the generated harness that assumes
`Inv32Source.ForwardRefines` (and `InverseSound` for exact output). Both refinements are
proved for main's bodies below.

## Execution refinement for main

`Inv32MainProved` proves `Inv32Source.ForwardRefines` and `Inv32Source.InverseSound` for main's
generated quote bodies, and `minimumGrossInput` from them. `inv37/Inv37MainGenerated` and
`pair/Inv37PairSwap` instantiate the INV-33, INV-34 and INV-37 `…_of_refinement` theorems
with these proofs. The chain, bottom up:

- `Inv32MainBodies`: the generated `_scaledProduct`, `_canBuy`, `quoteExactInput` and
  `quoteExactOutput` library bodies and both harness entry points, checked against the table;
- `Inv32ScaledExec`, `Inv32CanBuyExec`: the two helpers return `Inv32MainArith.scaled` and
  `Inv32MainArith.canBuy` for all words (with `q ≤ y` for `_canBuy`);
- `Inv32QuoteInShape`/`Loop`/`Exec`/`Call` and `Inv32QuoteOutShape`/`Loop`/`Exec`/`Call`: guards,
  the direct `Math.mulDiv` branches, both binary searches (`Inv32Loop.binarySearch`,
  `Inv32LowerSearch.lowerSearch`) and the harness wrappers, each returning the `Inv32` model value
  or reverting exactly when it is `none`;
- `Inv32MainWords`: checked word arithmetic used by those bodies;
- `Inv32MainObserved`: the one-word public call observation and `forwardRefines`.

The proofs use only `propext`, `Classical.choice`, `Quot.sound` and the `native_decide`/`bv_decide`
evaluation axioms of the generated-model bindings, as the audits in `Inv32MainProved` check.

`prove_inv32.py` requires `Inv32MainProved`, `Inv33Main`, `Inv35Proved`, `Inv36Proved`,
`Inv37MainGenerated` and, with `--with-pair`, `pair/Inv37PairSwap`. It builds every module they
import and every staged non-trading module, and prints the staged trading modules that nothing
required imports. On main those are the historical modules listed above, except
`inv34/Inv34Proved`. The runner does not stage `inv34/`, because
`Inv37MainGenerated.roundTripExactInput` covers INV-34 on main. Shared helpers such as
`CheckedWordCall` are also printed when no selected flag needs them.
