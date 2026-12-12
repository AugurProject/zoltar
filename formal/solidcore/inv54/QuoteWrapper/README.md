# INV-54 checked quote wrapper

[QuoteWrapperPublic.lean](QuoteWrapperPublic.lean) proves
`abi_return_of_represents` for the checked `earlyRefundAttoEth(uint256)`
entry. On a reachable represented snapshot with an admitted bid, the public
ABI observation equals the optional packed quote mapped through
`ABI.encodeWord`. The theorem also derives `InterpreterBridge` and
`PrefixBridge` at the same fuels. For a common parameter `fuel ≥ 131`,
the public entry receives `fuel + 23` and the isolated prefix receives
`fuel + 18`. At `fuel = 131`, the theorem covers 154 units for the public entry and 149 for the isolated prefix. These are the lowest budgets covered by this proof.

[QuoteWrapperBinding.lean](QuoteWrapperBinding.lean) reuses the structural
recognizer generator from published PrefixExecution. The closed tests check
the selector entry, the five packed storage descriptors, and the complete
Math.min, Math.ternary and SafeCast definitions. Recognizer soundness turns
the tests into the interpreter lookup equalities.

[QuoteWrapperReached.lean](QuoteWrapperReached.lean) instantiates the
published loop proofs in the actual wrapper entry context and rebased state.
The capacity runtime has the exact callee-entry frame after replacing its
locals. The rebase preserves the storage projection used by the search.
The isolated call executes the same symbolic search on the original state.
The actual capture, hoisted assignment, view declaration and comparison
finish with the exact capacity runtime after popping the prefix block.
This gives a zero return below capacity and preserves the full runtime,
including the storage projection and bid alias, on continuation.
Membership and sufficient fuel supply a successful search to both calls.

[QuoteWrapperBridge.lean](QuoteWrapperBridge.lean) connects this block to
the checked guard, division, capacity declaration and terminal product,
then proves the ABI observation. The blocked branch returns zero.
The option equality also accounts for division and product reverts on
inputs for which the packed quote is undefined.

[QuoteWrapperCut.lean](QuoteWrapperCut.lean) applies the public theorem
using QuoteCut's opening and prior segment to recover the admitted ID,
membership and representation. Its ABI return is unconditional under the
cut premises. It carries the original-cap floor-zero preview and both
smaller-cap conclusions for the same quote amount.

## Premises and scope

The snapshot theorem takes reachability of the book, its representation by
the interpreter storage projection, membership of the row, equality of
the narrow ID with that row's key, and sufficient fuel. The ABI calldata
word is the zero-extended ID, with its selector obtained from the pinned
slice. The cut theorem additionally takes the concrete mapping base,
storage equality, opening and prior history, quote receipt, existing owner,
unsettled bit, and suffix. Its later natural-cap conclusion requires
`cap ≤ terms.cap` and zero initial fill. Its packed-preview conclusion also
requires the floor's grid alignment. The result is a checked SolidCore
source-interpreter fact, with interpreter fuel budgets. Bytecode refinement,
EVM gas bounds, and realization of the cut's receipt premises by a chain
execution are outside this statement.

## Scoped replay

Prepare the SolidCore checkout with the pinned revision
commands in [QuoteRead's README](../QuoteRead/README.md). Run from the Zoltar
checkout with Lean and Lake 4.36.0, native solc 0.8.35, and Forge. QuoteRead's
recipe specifies Forge 1.5.1. Forge 1.9.0 also reproduces the pinned digests.
Set `SOLIDCORE` to the pinned checkout and use `LEAN`, `SOLC`, and `FORGE`
for tool paths outside PATH.

```sh
python3 -IB formal/solidcore/inv54/QuoteWrapper/replay.py
```

Replay reads QuoteRead and PrefixExecution from Zoltar commit
`d95e6068358499b10bf2710a4b89149ac7678b1f`, and takes QuoteCut and
the historical import closure from QuoteRead's pinned source revision.
It verifies the pinned SolidCore inputs, regenerates the quote slice,
checks both published digests, and compiles the necessary modules in scratch.
The symbolic execution roots use Lean's `propext`, `Quot.sound`, and
`Classical.choice`. The closed structural binding checks additionally use
`Lean.ofReduceBool` and `Lean.trustCompiler`, which the two public results
inherit. Replay checks these axiom sets by theorem name.

## Lean 4.36 and the pinned SolidCore revision

The pinned SolidCore revision changes two parts of the external-call model:

- It decodes calldata through private helpers that attach calldata pointers. `QuoteWrapperEntry` rewrites with `Inv48.AbiPointers.decode` from `../../inv48/Inv48AbiPointers.lean`, which the replay compiles first. That theorem proves the pointer-attaching decoder returns the plain decoded arguments when every parameter is a plain fixed-size type; here the single parameter is a `uint256`.
- A returned call's output is now `state.rawReturnData?.orElse (fun () => encodeValues? …)`. Only a native inline-Yul `return` sets `rawReturnData?`; every ordinary return clears it.

To follow the model, `invoke_entry` now states the new output expression exactly. `entry_returned_word` and `pinned_returned_word` take the extra hypothesis `after.rawReturnData? = none`. `wrapper_return` discharges that hypothesis by `rfl`, because the interpreter's ordinary return state sets `rawReturnData? := none`. The statements of `wrapper_return` and of the public results are unchanged.

Lean 4.36 also replaces `Lean.ofReduceBool` and `Lean.trustCompiler` with per-proof certificate axioms named `<owner>._native.native_decide.ax_<n>_<m>`. The replay strips certificates only from roots that used native reduction under Lean 4.28. It requires each such root to use exactly its expected certificate owners, then compares the remaining standard axioms exactly as before. The owners are the closed binding checks `checked_binding`, `checked_present`, `checked_wrapper_binding` and `checked_min_binding`.
