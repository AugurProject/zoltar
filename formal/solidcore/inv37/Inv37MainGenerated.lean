import Inv37SwapMain
import Inv32MainProved
/-!
# INV-33, INV-34 and INV-37 swap backing on main's generated quote harness

The `…_of_refinement` theorems of `Inv33Main` and `Inv37SwapMain` instantiated with the execution
refinements `Inv32MainProved.forwardRefines` and `Inv32MainProved.inverseSound`.
-/
namespace Inv37MainGenerated
open Inv32Source

/-- INV-33 on the generated harness. -/
theorem splitExactInput (x y a b fee u v : Nat)
    (hreserve : x + a < Inv32.word) (hy : y < Inv32.word) (htotal : a + b < Inv32.word)
    (hf : fee < Inv32.word)
    (first : returnsAmount "quoteExactInput" x y a fee u)
    (second : returnsAmount "quoteExactInput" (x + a) (y - u) b fee v) :
    ∃ out, returnsAmount "quoteExactInput" x y (a + b) fee out ∧ u + v ≤ out :=
  Inv33Main.splitExactInput_of_refinement Inv32MainProved.forwardRefines x y a b fee u v hreserve hy htotal hf
    first second

/-- INV-34 on the generated harness. -/
theorem roundTripExactInput (x y gross fee bought recovered : Nat)
    (hreserve : x + gross < Inv32.word) (hy : y < Inv32.word) (hf : fee < Inv32.word)
    (first : returnsAmount "quoteExactInput" x y gross fee bought)
    (back : returnsAmount "quoteExactInput" (y - bought) (x + gross) bought fee recovered) :
    recovered ≤ gross :=
  Inv33Main.roundTripExactInput_of_refinement Inv32MainProved.forwardRefines x y gross fee bought recovered
    hreserve hy hf first back

/-- INV-37 swap backing on the generated harness. -/
theorem swapBacking (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < Inv32.word) (hy : y < Inv32.word) (hg : gross < Inv32.word) (ho : out < Inv32.word)
    (hf : fee < Inv32.word)
    (quote : returnsAmount "quoteExactInput" x y gross fee out ∨
             returnsAmount "quoteExactOutput" x y out fee gross)
    (credit : x + gross ≤ afterIn) (debit : y - out ≤ afterOut) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 :=
  Inv37Main.swapBacking_of_refinement Inv32MainProved.forwardRefines Inv32MainProved.inverseSound x y gross out
    fee supply afterIn afterOut hx hy hg ho hf quote credit debit

end Inv37MainGenerated

/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``Inv37MainGenerated.splitExactInput, ``Inv37MainGenerated.roundTripExactInput,
      ``Inv37MainGenerated.swapBacking] do
    for dep in ← collectAxioms theoremName do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected axiom {dep} in {theoremName}"
