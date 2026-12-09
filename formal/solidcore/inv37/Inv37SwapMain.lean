import Inv33Main
import Inv37Reserve

/-!
# INV-37 swap backing for main's quotes

The product bounds are proved for main's quote model `Inv32.quoteExactInput` and
`Inv32.quoteExactOutput`. `swapBacking_of_refinement` transfers them to the generated
harness under `Inv32Source.ForwardRefines` and `Inv32Source.InverseSound`, which remain
to be proved for main's binary-search bodies. `Inv37Backing.swapBacking` states the
unconditional generated result and is historical until those refinements are proved.
-/

namespace Inv37Main
open Inv32

/-- An exact-input quote keeps the reserve product when the input reserve gains the
gross input and the output reserve pays the quote. -/
theorem exactInputProduct {x y gross fee out : Nat} (h : quoteExactInput x y gross fee = some out) :
    x * y ≤ (x + gross) * (y - out) := by
  obtain ⟨_, _, _, _, _, below, bound⟩ := Inv33Main.exactInputBound h
  have split : y * (gross * (bps - fee)) = (y - out) * (gross * (bps - fee)) + out * (gross * (bps - fee)) := by
    rw [← Nat.add_mul, Nat.sub_add_cancel (Nat.le_of_lt below)]
  have cost : out * (bps * x) ≤ (y - out) * (gross * (bps - fee)) := by
    rw [Nat.mul_add, split] at bound
    omega
  have fee : (y - out) * (gross * (bps - fee)) ≤ (y - out) * (gross * bps) :=
    Nat.mul_le_mul_left _ (Nat.mul_le_mul_left _ (Nat.sub_le bps fee))
  have scaled : bps * (out * x) ≤ bps * ((y - out) * gross) := by
    have e1 : bps * (out * x) = out * (bps * x) := by ring
    have e2 : bps * ((y - out) * gross) = (y - out) * (gross * bps) := by ring
    rw [e1, e2]
    omega
  have unit : out * x ≤ (y - out) * gross := Nat.le_of_mul_le_mul_left scaled (by decide)
  have e : (x + gross) * (y - out) = x * (y - out) + (y - out) * gross := by ring
  have ey : x * y = x * (y - out) + out * x := by
    rw [Nat.mul_comm out x, ← Nat.mul_add, Nat.sub_add_cancel (Nat.le_of_lt below)]
  rw [e, ey]
  omega

/-- An exact-output quote keeps the reserve product when the input reserve gains the
quoted gross input and the output reserve pays the target. -/
theorem exactOutputProduct {x y target fee gross : Nat} (h : quoteExactOutput x y target fee = some gross) :
    x * y ≤ (x + gross) * (y - target) := by
  unfold quoteExactOutput at h
  dsimp only at h
  split at h
  next valid =>
    obtain ⟨_, _, below, hf, _⟩ := valid
    injection h with eq
    have pos : 0 < (y - target) * (bps - fee) := Nat.mul_pos (by omega) (by omega)
    have cost : bps * x * target ≤ gross * ((y - target) * (bps - fee)) := (ceil_le pos).mp (Nat.le_of_eq eq)
    have fee : gross * ((y - target) * (bps - fee)) ≤ gross * ((y - target) * bps) :=
      Nat.mul_le_mul_left _ (Nat.mul_le_mul_left _ (Nat.sub_le bps fee))
    have scaled : bps * (target * x) ≤ bps * ((y - target) * gross) := by
      have e1 : bps * (target * x) = bps * x * target := by ring
      have e2 : bps * ((y - target) * gross) = gross * ((y - target) * bps) := by ring
      rw [e1, e2]
      omega
    have unit : target * x ≤ (y - target) * gross := Nat.le_of_mul_le_mul_left scaled (by decide)
    have e : (x + gross) * (y - target) = x * (y - target) + (y - target) * gross := by ring
    have ey : x * y = x * (y - target) + target * x := by
      rw [Nat.mul_comm target x, ← Nat.mul_add, Nat.sub_add_cancel (Nat.le_of_lt below)]
    rw [e, ey]
    omega
  next => contradiction

/-- INV-37 for a swap priced by main's quote model, with surplus reserves allowed and
LP supply fixed. -/
theorem swapBacking (x y gross out fee supply afterIn afterOut : Nat)
    (quote : quoteExactInput x y gross fee = some out ∨ quoteExactOutput x y out fee = some gross)
    (credit : x + gross ≤ afterIn) (debit : y - out ≤ afterOut) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 := by
  have product : x * y ≤ (x + gross) * (y - out) := by
    cases quote with
    | inl h => exact exactInputProduct h
    | inr h => exact exactOutputProduct h
  exact Inv37Source.reserveSurplus _ _ _ _ _ _ _ _ (Nat.mul_le_mul_right _ product) credit debit

/-- INV-37 for the generated quote harness, conditional on the execution refinements. -/
theorem swapBacking_of_refinement (forward : Inv32Source.ForwardRefines) (inverse : Inv32Source.InverseSound)
    (x y gross out fee supply afterIn afterOut : Nat)
    (hx : x < word) (hy : y < word) (hg : gross < word) (ho : out < word) (hf : fee < word)
    (quote : Inv32Source.returnsAmount "quoteExactInput" x y gross fee out ∨
             Inv32Source.returnsAmount "quoteExactOutput" x y out fee gross)
    (credit : x + gross ≤ afterIn) (debit : y - out ≤ afterOut) :
    x * y * supply^2 ≤ afterIn * afterOut * supply^2 := by
  refine swapBacking x y gross out fee supply afterIn afterOut ?_ credit debit
  cases quote with
  | inl h => exact .inl ((forward x y gross fee out hx hy hg hf).mp h)
  | inr h => exact .inr (inverse x y out fee gross hx hy ho hf h)

end Inv37Main

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv37Main.swapBacking, ``Inv37Main.swapBacking_of_refinement] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do throwError "Unexpected INV-37 axiom {dep}"
