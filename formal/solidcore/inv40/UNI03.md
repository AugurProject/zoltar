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

## Genesis bookkeeping after transfer

`Uni03.Genesis.source` selects the exact current `_burnRep` genesis block immediately after the generated `SafeERC20Ops.safeTransferFrom` capture. It binds the physical genesis fork-time read, the frozen-supply subtraction and the cumulative-burn addition. `afterTransferAll` covers every word-sized counter/input state under checked arithmetic and the current storage layout. A zero stored fork time selects cumulative burns; a positive time selects frozen supply. It derives the arithmetic outcome: either the exact counter write succeeds, or overflow/underflow returns the block's original runtime with panic `0x11`. Its success specification assumes no per-step arithmetic readiness.

`successful`, `successIff` and `reverted` extract the actual success guard, complete runtime effect and failure rollback. Physical readback preserves the unused counter and every other slot outside the two counter locations. A closed finite computation checks that the fixed `universes[0].forkTime` slot differs from slots 2 and 6; this preserves the stored fork status without assuming general Keccak injectivity.

`historyPrefix` takes a represented history of actual executions of these generated post-transfer blocks, one initial bounded counter pair and one initial fork-time read. It derives all later readbacks and word bounds. Before the genesis fork, cumulative burns equal their initial value plus the sum of successful fragment amounts. After it, frozen supply equals its initial value minus that sum, which cannot exceed the initial frozen supply. Rejected fragments leave the state and sum unchanged. The contexts may vary while retaining the current storage declarations and checked arithmetic. The argument does not assume intermediate counter bounds, arithmetic guards or fork-time reads.

`forkDeniedAfterHistory` composes that result with the unchanged complete current public fork selector. If the initial stored genesis fork time is positive, every represented prefix still causes a later fork attempt to revert, for any incoming value. The zero-value variant retains `Universe already forked` and its original-state rollback.

Seventeen generated-execution observations cover both counter branches, zero and maximum words, exact exhaustion, overflow/underflow rollback, temporary-scope restoration, four mixed successful/rejected histories, and actual subsequent public fork calls with values zero and one. They execute the internal post-transfer fragment; zero-amount fragment cases do not assert that the public `burnRep` zero-amount guard is bypassed.

This component does not execute or authenticate the preceding REP transfer, project complete public burn/fork transactions onto the fragment history, close the child-token burn path, or establish the initial successful fork. A normal fragment is not sufficient for a normal public burn: later getter checks or an enclosing revert can still roll back the transaction. Complete UNI-01/03/08 correspondence remains open and coverage remains 52/74. Exact pins, earlier statements and counterexamples are unchanged.
