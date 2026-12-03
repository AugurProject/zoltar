# INV-11 gross execution at 9b1cb1725a

`committedChoice` links a successful [ChoiceWrites](../ChoiceWrites/README.md)
occurrence to execution of the selected statements in the checked coordinator
model. It instantiates the INV-32 floor and product links over the coordinator's
own function table. The checked addition writes the new aggregate commitment.
The call then reads fork cash at offset 2, the new aggregate at branch offset 3,
and frozen commitment at fork offset 1. INV-32 proves the value captured by
the caller. The checked slice writes that exact value at branch offset 4 and
the theorem equates it to the gross word in ChoiceWrites' successful result.

`zeroGuard` shows that the coordinator stops before the library call when
frozen commitment is zero. `highGuard` covers the positive-denominator
high-limb rejection, including equality. A positive denominator and
a fitting quotient suffice for the success theorem even when the product
takes two words. Concrete interpreter fixtures begin before the two storage
aliases are bound and exercise the narrow path, wide success, high-limb
equality, both product widths at zero denominator, and checked aggregate overflow.

## Source correspondence and premises

- Replay archives Solidity and published proof sources from the exact
  repository revision. Solc resolves the original `choose` call to the
  vendored three-word overload. Independently, ChoiceWrites checks the
  ordered statements and the original contract's storage layout.
- The checked projection retains the original AST nodes for the two storage
  aliases and the statements from the commitment update through the parentCash
  assignment. It keeps the storage fields needed to preserve their slots and
  the compiler-resolved library dependencies. The prepared child and the exported commitment are inputs
  to the projection. Unused trailing branch fields are elided after parentCash.
  The checked body comparison fixes the complete order including the
  commitment update, guard, hoisted call, and write.
- The full checked floor and helper bodies and bindings must match the
  INV-32 patterns in the coordinator table. The separate INV-32 harness is
  regenerated from pinned sources to build the reused modules. Replay stages
  its library-link module without the four unrelated trading-specific
  quote/comparison links. The proof definitions used by this result are
  preserved verbatim.
- The symbolic cut follows the earlier parentCash read and backing write.
  The storage aliases are already bound to the source and prepared child rows.
  The caller supplies the initial logical storage reads, the exported commitment
  local, the checked context, and physical separation of the commitment write
  from both fork operands. The rest of
  ChoiceWrites' prefix, import receipt, and transaction correspondence
  premises still apply. The quotient is an execution conclusion at this
  occurrence.

## Replay

Run from the Zoltar checkout with Python 3.11.2, native solc 0.8.35, Lean and Lake 4.28.0,
and Forge 1.5.1 on PATH. The checkout needs the Git objects for the proof
baseline and the patch revision below. Lake fetches the pinned dependencies.

```sh
work=$(mktemp -d)
core="$work/solidity-lean"
git clone --no-checkout https://github.com/paradigmxyz/solidity-lean.git "$core"
git -C "$core" checkout --detach 6f899b80263ba63aa69b46aed4907c9e37e0b06e
git show da8c80a1d7704238c558340f3f7ba92219d374b1:formal/solidcore/solidcore.patch > "$work/solidcore.patch"
git -C "$core" apply "$work/solidcore.patch"
(cd "$core" && lake build SolidCore.Solidity.Checked SolidCore.Solidity.Interpreter Mathlib.Data.BitVec Mathlib.Tactic.Ring)
python3 -B formal/solidcore/inv11/GrossExecution/replay.py \
  --lean "$(command -v lean)" --solc "$(command -v solc)" --solidcore "$core"
```

The driver checks the provided SolidCore revision and pinned lowering and
interpreter inputs. It uses a temporary build and checks exact recursive
Lean axiom reports for the exported theorems and fixtures.

All audited roots report exactly `propext`, `Classical.choice`, `Quot.sound`,
`Lean.ofReduceBool`, and `Lean.trustCompiler`. The latter two enter through
the coordinator's native acceptance and shape checks, the native fixtures,
and imported INV-32 computations. In particular, both floor execution roots
use native checks in `Inv32Mul512.impossibleBranch` and
`Inv32ProductValues.biggest`, and the rejection root also uses
`Inv32BoolHelper.computed` and `Inv32PanicChoice.computes`. The floor success
roots additionally use the `bv_decide` reductions in
`Inv32Newton.initial`, `Inv32Newton.lowbitOfOdd`, and `Inv32WideEntry.lowBitPos`.
The exact reports reject any additional axiom, including `sorryAx`.
