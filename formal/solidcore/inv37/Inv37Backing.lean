import Inv37Swap
import Inv37Reserve

namespace Inv37Source

/-- Input/output reserves are ordered in the trade direction. Both generated
quote entry points cover either direction. Surplus reserves are allowed and
LP supply is held fixed across the swap. -/
theorem swapBacking (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < Inv32.word) (hy : y < Inv32.word) (hg : gross < Inv32.word)
    (ho : out < Inv32.word) (hf : fee < Inv32.word)
    (quote : Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∨
             Inv32Source.returnsAmount "quoteExactOutput" x y out fee gross)
    (credit : x + gross ≤ afterIn) (debit : y - out ≤ afterOut) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 := by
  have product : x * y ≤ (x + gross) * (y - out) := by
    cases quote with
    | inl h => exact exactInputProduct _ _ _ _ _ hx hy hg hf h
    | inr h => exact exactOutputProduct _ _ _ _ _ hx hy ho hg hf h
  exact reserveSurplus _ _ _ _ _ _ _ _ (Nat.mul_le_mul_right _ product) credit debit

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
  for name in #[``Inv37Source.addition, ``Inv37Source.removal, ``Inv37Source.donation,
      ``Inv37Source.swapBacking] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do throwError "Unexpected INV-37 axiom {dep}"
