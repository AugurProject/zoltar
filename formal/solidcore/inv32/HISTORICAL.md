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
`Inv32Source.ForwardRefines` (and `InverseSound` for exact output). Those two
refinements are not yet proved for main's bodies, so the generated-contract trading
claims stay open until they are.

## Execution refinement for main (in progress)

`ForwardRefines` and `InverseSound` for main's quote bodies are not proved yet, so
INV-32, INV-33, INV-34 and the INV-37 swap sentence remain uncovered at the
execution level. Two modules hold the parts proved so far:

- `Inv32MainArith`, over `Nat`:
  - `_scaledProduct` and `_canBuy`, written as main lowers them, decide exactly
    `x*q*10000 ≤ a*(y-q)*f` (`canBuy_iff`);
  - both search targets equal the `Inv32Source` models (`forwardThreshold`,
    `inverseThreshold`, `forwardModel`, `inverseModel`).
- `Inv32LowerSearch`: the lower-midpoint loop that `quoteExactOutput` uses.

Still needed:
- the `_scaledProduct`, `_canBuy` and quote body executions on the generated model;
- single-word observation and dispatch;
- the two refinement theorems themselves.
