import Inv37PairCheck
import Inv37SwapMain

/-! INV-37 for swaps at the pair's reserve check, for main's quote model and, under the
execution refinements, for the generated quote harness. -/
namespace Inv37Main
open Inv37Source Inv32Division

/-- A passing pair check at the swap minima, with the trade priced by main's quote model. -/
theorem swapBackingAtCheck (x y gross out fee supply afterIn afterOut : Nat)
    (hy : y < R) (hi : afterIn < R) (hout : afterOut < R) (sumFits : x + gross < R)
    (quote : Inv32.quoteExactInput x y gross fee = some out ∨ Inv32.quoteExactOutput x y out fee = some gross)
    (passed : passedReserveCheck afterIn afterOut (x + gross) (y - out) ∨
              passedReserveCheck afterOut afterIn (y - out) (x + gross)) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 := by
  have diffFits := lt_of_le_of_lt (Nat.sub_le y out) hy
  have bounds : x + gross ≤ afterIn ∧ y - out ≤ afterOut := by
    cases passed with
    | inl h => exact observedMinima _ _ _ _ hi hout sumFits diffFits h
    | inr h =>
      have b := observedMinima _ _ _ _ hout hi diffFits sumFits h
      exact ⟨b.2, b.1⟩
  exact swapBacking _ _ _ _ _ _ _ _ quote bounds.1 bounds.2

/-- The same through the generated quote harness, conditional on the execution refinements. -/
theorem swapBackingAtCheck_of_refinement (forward : Inv32Source.ForwardRefines)
    (inverse : Inv32Source.InverseSound) (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < R) (hy : y < R) (hg : gross < R) (ho : out < R) (hf : fee < R)
    (hi : afterIn < R) (hout : afterOut < R) (sumFits : x + gross < R)
    (quote : Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∨
             Inv32Source.returnsAmount "quoteExactOutput" x y out fee gross)
    (passed : passedReserveCheck afterIn afterOut (x + gross) (y - out) ∨
              passedReserveCheck afterOut afterIn (y - out) (x + gross)) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 := by
  refine swapBackingAtCheck x y gross out fee supply afterIn afterOut hy hi hout sumFits ?_ passed
  cases quote with
  | inl h => exact .inl ((forward x y gross fee out hx hy hg hf).mp h)
  | inr h => exact .inr (inverse x y out fee gross hx hy ho hf h)

end Inv37Main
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
  for name in #[``Inv37Main.swapBackingAtCheck, ``Inv37Main.swapBackingAtCheck_of_refinement] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do throwError "Unexpected INV-37 pair axiom {dep}"
