import Lean

namespace Inv41.FloorRead
set_option maxRecDepth 4096
set_option maxHeartbeats 2000000

-- The six Solidity tests set bits 7 through 2 of the result.
private def stage (x r shift : Nat) : Nat :=
  r ||| ((if x >>> r > 2 ^ (2 ^ shift) - 1 then 1 else 0) <<< shift)

private def high (x : Nat) : Nat :=
  stage x (stage x (stage x (stage x (stage x (stage x 0 7) 6) 5) 4) 3) 2

-- EVM BYTE indexes a 32-byte word from the most significant end.
private def tableByte (i : Nat) : Nat :=
  if i < 32 then
    (0x0000010102020202030303030303030300000000000000000000000000000000 >>>
      (8 * (31 - i))) % 256
  else 0

def sourceLog2 (x : Nat) : Nat :=
  let r := high x
  r ||| tableByte (x >>> r)

private def stageIndex (j r shift : Nat) : Nat :=
  r ||| ((if r + 2 ^ shift ≤ j then 1 else 0) <<< shift)

private theorem stage_eq (x r shift : Nat) (nz : x ≠ 0) :
    stage x r shift = stageIndex x.log2 r shift := by
  have pow : 0 < 2 ^ (2 ^ shift : Nat) := Nat.two_pow_pos _
  have test : x >>> r > 2 ^ (2 ^ shift) - 1 ↔ r + 2 ^ shift ≤ x.log2 := by
    rw [Nat.shiftRight_eq_div_pow]
    have div := Nat.le_div_iff_mul_le (x := 2 ^ (2 ^ shift : Nat)) (y := x)
      (Nat.two_pow_pos r)
    rw [← Nat.pow_add, Nat.add_comm (2 ^ shift) r] at div
    have log := not_congr (Nat.log2_lt nz (k := r + 2 ^ shift))
    omega
  simp [stage, stageIndex, test]

private def highIndex (j : Nat) : Nat :=
  stageIndex j (stageIndex j (stageIndex j (stageIndex j
    (stageIndex j (stageIndex j 0 7) 6) 5) 4) 3) 2

private theorem highIndex_eq :
    ∀ j : Fin 256, highIndex j.val = j.val / 4 * 4 := by decide


private theorem table_correct : ∀ i : Fin 16, tableByte i.val = i.val.log2 := by decide

private theorem combine :
    ∀ j : Fin 256, j.val / 4 * 4 ||| (j.val % 4) = j.val := by decide

theorem sourceLog2_eq (x : Nat) (width : x < 2^256) :
    sourceLog2 x = x.log2 := by
  by_cases nz : x = 0
  · subst x
    decide
  have jBound := (Nat.log2_lt nz).mpr width
  let j : Fin 256 := ⟨x.log2, jBound⟩
  have rEq : high x = x.log2 / 4 * 4 := by
    simp only [high, stage_eq _ _ _ nz]
    exact highIndex_eq j
  let r := x.log2 / 4 * 4
  let i := x >>> r
  have clipped (k : Nat) : i < 2^k ↔ x.log2 < r + k := by
    dsimp [i]
    rw [Nat.shiftRight_eq_div_pow, Nat.div_lt_iff_lt_mul (Nat.two_pow_pos r),
      ← Nat.pow_add, Nat.add_comm k r, Nat.log2_lt nz]
  have iBound : i < 16 := (clipped 4).mpr (by dsimp [r]; omega)
  have iNZ : i ≠ 0 := by
    have h := not_congr (clipped 0)
    simp only [Nat.pow_zero, Nat.add_zero, Nat.not_lt] at h
    have := h.mpr (by dsimp [r]; omega)
    omega
  have iLog : i.log2 = x.log2 % 4 := by
    have upper := (Nat.log2_lt iNZ).mpr
      ((clipped (x.log2 % 4 + 1)).mpr (by dsimp [r]; omega))
    have lower := not_congr ((Nat.log2_lt iNZ (k := x.log2 % 4)).trans (clipped _))
    have := lower.mpr (by dsimp [r]; omega)
    omega
  unfold sourceLog2
  rw [rEq]
  change r ||| tableByte i = x.log2
  rw [show tableByte i = i.log2 from table_correct ⟨i, iBound⟩, iLog]
  exact combine j

#print axioms sourceLog2_eq

end Inv41.FloorRead
