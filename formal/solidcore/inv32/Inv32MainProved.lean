import Inv32MainObserved
import Inv32QuoteOutCall
/-!
# INV-32 on main's generated exact-input and exact-output entry points

`Inv32Source.quote` typechecks the generated `TwoWayConstantProductMathHarness` and calls its
public function in SolidCore's interpreter. `forwardRefines` and `inverseSound` connect those
observations, including reverts, to `Inv32.quoteExactInput` and `Inv32.quoteExactOutput` for every
word-sized input; `minimumGrossInput` combines them with the arithmetic minimality theorem.
-/
open SolidCore.Solidity.Source Inv32Division Inv32Dispatch Inv32Observed Inv32MainObserved
namespace Inv32MainProved

theorem inverseExecution (x y q f : Nat) (hx : x<R) (hy : y<R) (hq : q<R) (hf : f<R) :
    Inv32Source.quote "quoteExactOutput" x y q f = observation (Inv32.quoteExactOutput x y q f) := by
  apply publicQuote .inverse
  rw [Inv32MainBodies.WrapOut.checkedBody]
  exact Inv32QuoteOutCall.wrapper 49693 ctx initial x y q f hx hy hq hf

theorem forwardRefines : Inv32Source.ForwardRefines := Inv32MainObserved.forwardRefines

theorem inverseSound : Inv32Source.InverseSound := by
  intro x y q f out hx hy hq hf returned
  unfold Inv32Source.returnsAmount at returned
  rw [inverseExecution x y q f hx hy hq hf] at returned
  cases h : Inv32.quoteExactOutput x y q f <;> simp_all [observation]

/-- For the checked Solidity harness on main, an exact-output quote returns the minimum gross
    input whose exact-input quote reaches the requested output. -/
theorem minimumGrossInput (x y target fee quoted gross : Nat)
    (hx : x < Inv32.word) (hy : y < Inv32.word) (ht : target < Inv32.word)
    (hf : fee < Inv32.word) (hg : gross < Inv32.word)
    (returned : Inv32Source.returnsAmount "quoteExactOutput" x y target fee quoted) :
    quoted ≤ gross ↔ ∃ out, Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∧ target ≤ out :=
  Inv32Source.minimumGrossInput_of_refinement forwardRefines inverseSound x y target fee quoted gross hx hy ht hf hg
    returned

end Inv32MainProved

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
  for theoremName in #[``Inv32MainProved.forwardRefines, ``Inv32MainProved.inverseSound,
      ``Inv32MainProved.minimumGrossInput] do
    for dep in ← collectAxioms theoremName do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected axiom {dep} in {theoremName}"
