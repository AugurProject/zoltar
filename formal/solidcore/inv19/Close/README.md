# INV-19 close accounting correspondence

`Close.reconcile` applies the published `Inv19.proceeds` theorem to the
collateral operands recovered from the adapter and engine close flow at
`0909d7166e77fc1360747c3a330e8f9103e1251e`. `Close.one_unit` specializes the
positive-gross path to a literal one-unit shortfall. Canonical coordinator
creation additionally requires the shortfall to meet the configured minimum.

The replay checks that this commit's Solidity tree agrees with the published
binder's baseline, checks the worktree input bytes, and typechecks with native
solc 0.8.35. The additional lowerer consumes the typed statement tree for the
accounting slice. It reads the capacity selection, early returns, checked gross
product, storage assignment, checked withdrawal increment, surplus guard and
subtraction, cap assignment, recipient and amount expressions, zero-send guard,
and the two reported balance checks. The Lean projection keeps the engine's
stored clearing and the adapter's memory result separately. On the unopened
path the storage has no write and the result starts at zero. The freshness
premise supplies the previous zero clearing of the canonically wired engine.

The operands in the trace represent engine to adapter, adapter to the configured
burn address, and adapter to fork authority, in source execution order.
An unopened close has no collateral send. Zero capacity or zero funded lots
leave the engine's gross zero and skip its send and the burn. The opened
adapter still enters its fork send with zero in those cases. The library then
returns before reading a balance or calling the token. Each token operand is
derived by filtering the corresponding library call through this guard.

## Execution and observation boundary

The Lean evaluator is a source accounting projection. Interpret its inputs as
typed values from one actual successful canonical close with distinct engine,
adapter, burn and fork accounts and the same configured collateral token. Its
successful result is necessary on that path. Full Solidity execution also
requires the adapter authority, reentrancy and deadline checks, the engine
controller, initialization, deadline and finalization checks, the preview target
and grid checks, and successful completion of the REP custody and remainder
tail. An enclosing coordinator transaction must also finish successfully for
the movements to persist. A later revert rolls them back.

The fork time, quote funding result, and timestamp are the observations at their
respective reached calls. The projection preserves short-circuit evaluation of
the eligibility gates and uses checked subtraction on the timestamp from the
second settlement-timestamp read. The floor is the reached `_lotFloor` result
using the conservative price, and defaults to zero on the ineligible path.
`funded` and `marginal` come from the reached ranking and bid reads. The
projection leaves quote and ranking internals, external read success and the
coordinator's downstream balance changes to the execution premise. The two
checked preview products and the withdrawal addition are evaluated in Lean.

On a positive operand, `Observed` uses the four uint256 values returned by
`balanceOf` on that send's sender and recipient, before and after the token
call. It requires token code, call success, empty returndata or a successful
decode to true, and both source balance equations with checked addition. On
the zero operand there is no token observation. The identity movement in
that case is a virtual boundary at the skipped leg. The two adapter seam
equalities are explicit premises relating adjacent boundaries, including any
virtual boundaries. They capture the absence of an unaccounted adapter
balance change between the local reads. Actual balance claims require truthful
readings of the same ledger at those boundaries. A token can otherwise report
values that satisfy the local equations. Fork credit is measured at its
incoming send, before the coordinator's settlement pull. Adapter restoration
is measured at the end of the three collateral legs, before the REP tail.

## Focused replay

```sh
SC=/path/to/built/patched/solidity-lean bash formal/solidcore/inv19/Close/replay.sh
```

Use Lean 4.28.0 and native solc 0.8.35 on PATH (or set `LEAN` and `SOLC_035`). The SolidCore revision and setup are documented in the [INV-19 replay notes](../README.md#replay).

The replay writes generated sources and Lean build products to temporary
storage, checks the branch examples in `Close.lean`, and audits the two public
theorems' axioms.
