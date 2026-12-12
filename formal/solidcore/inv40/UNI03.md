# UNI-03/08 current accounting suffix

The source baseline remains `4e35331bcc`, native solc `0.8.39+commit.ce47f2c8`, SolidCore `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0.

`Uni03.source` binds the final five statements of the actual generated `forkUniverse` body, immediately after `_burnRep`. `Uni03.accountingSuffix` executes that exact list, including its event, from one initial runtime. Its premises are bounded supply and universe ID, threshold no greater than supply, a bounded immutable burn divisor at least five, actual storage/event layouts, an ABI-sized sender, and the initial local/immutable readbacks. It derives every intermediate assignment, declaration, checked arithmetic result, storage resolution and event encoding. It does not assume per-step execution readiness.

The result preserves the exact ordered physical writes: first the child theoretical-supply snapshot, then the nested caller/universe migration-credit word. It also derives the final local supply and credit. The snapshot equals supply minus the admission haircut; credit plus haircut equals threshold, and credit retains at least four-fifths of threshold. `Uni03.thresholdBound` and `thresholdZeroIff` reuse INV-40's existing ceiling-threshold mathematics. `currentLayout` and `currentEvent` discharge layout premises from the generated current context.

The storage conclusion is an ordered-write equality. `Uni03.physicalAccounting` additionally derives both physical readbacks from current generated storage/event declarations, with one explicit condition that the two normalized physical slots differ. It frames every other slot. These results assume no Keccak injectivity and do not claim independent readback when the two locations coincide. Five native generated-suffix fixtures cover zero supply, exact and rounded division, zero haircut, and a larger divisor. They check both actual physical locations, final locals, sentinel storage and event payload/encoding dimensions.

This is a partial correspondence component. It does not execute the public fork prefix, establish the external canonical REP burn, derive the supply/threshold inputs from a full fork history, or close UNI-03/08. Those obligations stay open and catalogue coverage remains 52/74. All earlier counterexamples and exact reviewed pins remain unchanged.

```sh
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-fork-guards
```

The generic local-assignment proof is isolated in `Uni03LocalWords` so this endpoint retains the runner’s existing optional-proof-group staging boundaries. The labels-only helper and production driver are unchanged.

The additive root imports `Uni03ForkAccountingProved`, which recursively permits only the standard axioms and Boolean native-decision certificates. Pure accounting results permit only the standard axioms. The original source-identity registry is unchanged.
