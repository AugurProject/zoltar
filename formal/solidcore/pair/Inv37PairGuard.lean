import Inv37PairCheck
import Inv37Backing

/-! INV-37 for swaps at the pair's reserve check, through the generated quote harness.
Historical on main until `Inv32Source.ForwardRefines` and `InverseSound` are proved;
see `Inv37PairMain.swapBackingAtCheck_of_refinement`. -/
namespace Inv37Source

/-- A passing pair check at the expected swap minima discharges both reserve
bounds. The quote is evaluated through the generated public quote harness. -/
theorem swapBackingAtCheck (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < R) (hy : y < R) (hg : gross < R) (ho : out < R) (hf : fee < R)
    (hi : afterIn < R) (hout : afterOut < R) (sumFits : x + gross < R)
    (quote : Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∨
             Inv32Source.returnsAmount "quoteExactOutput" x y out fee gross)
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
  exact swapBacking _ _ _ _ _ _ _ _ hx hy hg ho hf quote bounds.1 bounds.2

end Inv37Source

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
  for name in #[``Inv37Source.swapBackingAtCheck] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do throwError "Unexpected INV-37 pair axiom {dep}"
