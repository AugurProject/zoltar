import Inv32Source

/-!
# INV-33 and INV-34 for main's exact-input quote

`Inv32.quoteExactInput` models main's `TwoWayConstantProductMath.quoteExactInput`
(#1864): with fee factor `f = bps - fee`, the output is `⌊y·a·f / (bps·x + a·f)⌋`, and a
zero output reverts. The direct and binary-search branches compute the same value. The
theorems here are proved for that model. The `…_of_refinement` forms transfer them to
the generated harness under `Inv32Source.ForwardRefines`, which remains to be proved for
main's binary-search bodies.
-/

namespace Inv33Main
open Inv32

theorem exactInputBound {x y g fee out : Nat} (h : quoteExactInput x y g fee = some out) :
    0 < x ∧ 0 < y ∧ 0 < g ∧ fee < bps ∧ 0 < out ∧ out < y ∧
      out * (bps * x + g * (bps - fee)) ≤ y * (g * (bps - fee)) := by
  unfold quoteExactInput at h
  dsimp only at h
  split at h
  next valid =>
    obtain ⟨hx, hy, hg, hf, ho⟩ := valid
    injection h with eq
    subst out
    have pos : 0 < bps * x + g * (bps - fee) := by
      have : 0 < bps * x := Nat.mul_pos (by decide) hx
      omega
    refine ⟨hx, hy, hg, hf, ho, ?_, Nat.div_mul_le_self _ _⟩
    apply (Nat.div_lt_iff_lt_mul pos).mpr
    have : 0 < y * (bps * x) := Nat.mul_pos hy (Nat.mul_pos (by decide) hx)
    rw [Nat.mul_add]
    omega
  next => contradiction

/-- Any input with a positive floor quote succeeds and returns that quote. -/
theorem exactInputOfBound {x y g fee : Nat} (hx : 0 < x) (hy : 0 < y) (hg : 0 < g) (hf : fee < bps)
    (out : Nat) (hout : 0 < out) (bound : out * (bps * x + g * (bps - fee)) ≤ y * (g * (bps - fee))) :
    ∃ w, quoteExactInput x y g fee = some w ∧ out ≤ w := by
  have pos : 0 < bps * x + g * (bps - fee) := by
    have : 0 < bps * x := Nat.mul_pos (by decide) hx
    omega
  have le : out ≤ y * (g * (bps - fee)) / (bps * x + g * (bps - fee)) :=
    (Nat.le_div_iff_mul_le pos).mpr bound
  refine ⟨_, ?_, le⟩
  unfold quoteExactInput
  dsimp only
  rw [ite_eq_left ⟨hx, hy, hg, hf, by omega⟩]

/-- INV-33. Splitting a same-direction exact-input trade into two successful swaps cannot
increase total output. The second leg uses the reserves after the first: the input
reserve gains the whole gross input, including the retained fee. -/
theorem splitExactInput (x y a b fee u v : Nat)
    (first : quoteExactInput x y a fee = some u)
    (second : quoteExactInput (x + a) (y - u) b fee = some v) :
    ∃ w, quoteExactInput x y (a + b) fee = some w ∧ u + v ≤ w := by
  obtain ⟨hx, hy, ha, hf, hu0, huy, hu⟩ := exactInputBound first
  obtain ⟨_, _, hb, _, _, _, hv⟩ := exactInputBound second
  have retained : a * (bps - fee) ≤ a * bps := Nat.mul_le_mul_left a (Nat.sub_le bps fee)
  have sum : (a + b) * (bps - fee) = a * (bps - fee) + b * (bps - fee) := Nat.add_mul _ _ _
  have reserve : bps * (x + a) = bps * x + a * bps := by rw [Nat.mul_add, Nat.mul_comm bps a]
  have split : y * (b * (bps - fee)) = (y - u) * (b * (bps - fee)) + u * (b * (bps - fee)) := by
    rw [← Nat.add_mul, Nat.sub_add_cancel (Nat.le_of_lt huy)]
  rw [reserve] at hv
  have widen : v * (bps * x + a * (bps - fee) + b * (bps - fee)) ≤
      v * (bps * x + a * bps + b * (bps - fee)) := Nat.mul_le_mul_left v (by omega)
  have total : (u + v) * (bps * x + (a + b) * (bps - fee)) ≤ y * ((a + b) * (bps - fee)) := by
    rw [sum]
    have e1 : (u + v) * (bps * x + (a * (bps - fee) + b * (bps - fee))) =
        u * (bps * x + a * (bps - fee)) + u * (b * (bps - fee)) +
          v * (bps * x + a * (bps - fee) + b * (bps - fee)) := by ring
    have e2 : y * (a * (bps - fee) + b * (bps - fee)) = y * (a * (bps - fee)) + y * (b * (bps - fee)) :=
      Nat.mul_add _ _ _
    rw [e1, e2]
    omega
  obtain ⟨w, hw, le⟩ := exactInputOfBound hx hy (by omega) hf (u + v) (by omega) total
  exact ⟨w, hw, le⟩

/-- INV-34. Sending all output of a successful exact-input swap straight back through the
same pair, with no intervening reserve change, yields at most the original input. -/
theorem roundTripExactInput (x y gross fee bought recovered : Nat)
    (first : quoteExactInput x y gross fee = some bought)
    (back : quoteExactInput (y - bought) (x + gross) bought fee = some recovered) :
    recovered ≤ gross := by
  obtain ⟨hx, _, _, _, _, below, forward⟩ := exactInputBound first
  obtain ⟨hr, _, _, _, _, _, reverse⟩ := exactInputBound back
  have netBelow (n : Nat) : n * (bps - fee) ≤ n * bps := Nat.mul_le_mul_left n (Nat.sub_le bps fee)
  -- The first quote prices the bought units: bps·x·bought ≤ (y - bought)·gross·f.
  have split : y * (gross * (bps - fee)) = (y - bought) * (gross * (bps - fee)) + bought * (gross * (bps - fee)) := by
    rw [← Nat.add_mul, Nat.sub_add_cancel (Nat.le_of_lt below)]
  have cost : bought * (bps * x) ≤ (y - bought) * (gross * (bps - fee)) := by
    rw [Nat.mul_add, split] at forward
    omega
  -- So x·bought·f ≤ bps·x·bought ≤ (y - bought)·gross·bps.
  have priced : (x + gross) * (bought * (bps - fee)) ≤ gross * (bps * (y - bought) + bought * (bps - fee)) := by
    have a1 : x * (bought * (bps - fee)) ≤ bought * (bps * x) := by
      calc x * (bought * (bps - fee)) ≤ x * (bought * bps) := Nat.mul_le_mul_left x (netBelow bought)
        _ = bought * (bps * x) := by ring
    have a2 : (y - bought) * (gross * (bps - fee)) ≤ gross * (bps * (y - bought)) := by
      calc (y - bought) * (gross * (bps - fee)) ≤ (y - bought) * (gross * bps) :=
            Nat.mul_le_mul_left _ (netBelow gross)
        _ = gross * (bps * (y - bought)) := by ring
    have e1 : (x + gross) * (bought * (bps - fee)) = x * (bought * (bps - fee)) + gross * (bought * (bps - fee)) :=
      Nat.add_mul _ _ _
    have e2 : gross * (bps * (y - bought) + bought * (bps - fee)) =
        gross * (bps * (y - bought)) + gross * (bought * (bps - fee)) := Nat.mul_add _ _ _
    rw [e1, e2]
    omega
  have pos : 0 < bps * (y - bought) + bought * (bps - fee) := by
    have : 0 < bps * (y - bought) := Nat.mul_pos (by decide) hr
    omega
  exact Nat.le_of_mul_le_mul_right (Nat.le_trans reverse priced) pos

/-- Equality example: fee-free, exactly divisible. Two units buy one, which buys back two. -/
example : quoteExactInput 2 2 2 0 = some 1 ∧ quoteExactInput 1 4 1 0 = some 2 := by decide

end Inv33Main

namespace Inv33Main
open Inv32Source

/-- INV-33 for the generated harness, conditional on the execution refinement. -/
theorem splitExactInput_of_refinement (forward : ForwardRefines) (x y a b fee u v : Nat)
    (hreserve : x + a < Inv32.word) (hy : y < Inv32.word) (htotal : a + b < Inv32.word)
    (hf : fee < Inv32.word)
    (first : returnsAmount "quoteExactInput" x y a fee u)
    (second : returnsAmount "quoteExactInput" (x + a) (y - u) b fee v) :
    ∃ out, returnsAmount "quoteExactInput" x y (a + b) fee out ∧ u + v ≤ out := by
  have f1 := (forward x y a fee u (by omega) hy (by omega) hf).mp first
  have f2 := (forward (x + a) (y - u) b fee v hreserve (by omega) (by omega) hf).mp second
  obtain ⟨w, hw, le⟩ := splitExactInput x y a b fee u v f1 f2
  exact ⟨w, (forward x y (a + b) fee w (by omega) hy htotal hf).mpr hw, le⟩

/-- INV-34 for the generated harness, conditional on the execution refinement. -/
theorem roundTripExactInput_of_refinement (forward : ForwardRefines)
    (x y gross fee bought recovered : Nat)
    (hreserve : x + gross < Inv32.word) (hy : y < Inv32.word) (hf : fee < Inv32.word)
    (first : returnsAmount "quoteExactInput" x y gross fee bought)
    (back : returnsAmount "quoteExactInput" (y - bought) (x + gross) bought fee recovered) :
    recovered ≤ gross := by
  have f1 := (forward x y gross fee bought (by omega) hy (by omega) hf).mp first
  have hb : bought < y := (exactInputBound f1).2.2.2.2.2.1
  have f2 := (forward (y - bought) (x + gross) bought fee recovered (by omega) hreserve (by omega) hf).mp back
  exact roundTripExactInput x y gross fee bought recovered f1 f2

end Inv33Main

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv33Main.splitExactInput, ``Inv33Main.roundTripExactInput,
      ``Inv33Main.splitExactInput_of_refinement, ``Inv33Main.roundTripExactInput_of_refinement] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do throwError "Unexpected INV-33/34 axiom {dep}"
