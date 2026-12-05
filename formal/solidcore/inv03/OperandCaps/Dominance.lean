import Caps

namespace Inv03.OperandCaps

def ceilRatio (n d : Nat) := (n + (d - 1)) / d

private theorem covers (n d : Nat) (positive : 0 < d) : n ≤ ceilRatio n d * d := by
  have eq := Nat.div_add_mod (n + (d - 1)) d
  have rem := Nat.mod_lt (n + (d - 1)) positive
  unfold ceilRatio
  rw [Nat.mul_comm d] at eq
  omega

private theorem rounded_le {n d k : Nat} (positive : 0 < d) (bound : n ≤ k * d) :
    ceilRatio n d ≤ k := by
  apply Nat.le_of_lt_succ
  apply (Nat.div_lt_iff_lt_mul positive).mpr
  rw [Nat.succ_mul]
  omega

private theorem remainder_le (q p s b : Nat) (backed : q ≤ p) (pos : 0 < s) (burn : b ≤ s) :
    q - q * b / s ≤ ceilRatio (p * (s - b)) s := by
  have rem := Nat.mod_lt (q * b) pos
  have split := Nat.div_add_mod (q * b) s
  rw [Nat.mul_comm s] at split
  have cap := Nat.le_trans (Nat.mul_le_mul_right (s - b) backed) (covers (p * (s - b)) s pos)
  have parts : q * b + q * (s - b) = q * s := by rw [← Nat.mul_add]; congr 1; omega
  have next : q * s < (q * b / s + ceilRatio (p * (s - b)) s + 1) * s := by
    simp only [Nat.add_mul, Nat.one_mul]
    omega
  have := Nat.lt_of_mul_lt_mul_right next
  omega

/-- Trace one stored question through its actual input snapshot. Copies include
inherited and frozen lookups. A fee debit also covers a materialized view. -/
inductive Snapshot : Nat → Nat → Prop where
  | empty : Snapshot 0 0
  | first {p} : Snapshot 0 p → (a : Nat) → p + a < limit → Snapshot a (p + a)
  | mint {q p} : Snapshot q p → (shares supply : Nat) → 0 < supply →
      p + ceilRatio (shares * p) supply < limit →
      Snapshot (q + ceilRatio (shares * q) supply) (p + ceilRatio (shares * p) supply)
  | redeem {q p} : Snapshot q p → (burn supply : Nat) → 0 < supply → burn ≤ supply →
      Snapshot (q - (if burn = supply then q else q * burn / supply)) (ceilRatio (p * (supply - burn)) supply)
  | fee {q p} : Snapshot q p → (debit : Nat) → debit ≤ q → Snapshot (q - debit) p
  | copy {q p} : Snapshot q p → Snapshot q p

theorem Snapshot.bounds {q p} (h : Snapshot q p) : q ≤ p ∧ p < limit := by
  induction h with
  | empty => exact ⟨by decide, by decide⟩
  | first _ a guard _ => exact ⟨by omega, guard⟩
  | mint _ shares supply pos guard ih =>
    exact ⟨Nat.add_le_add ih.1 (rounded_le pos
      (Nat.le_trans (Nat.mul_le_mul_left shares ih.1) (covers _ _ pos))), guard⟩
  | redeem _ burn supply pos bounded ih =>
    refine ⟨?_, Nat.lt_of_le_of_lt (rounded_le pos (Nat.mul_le_mul_left _ (Nat.sub_le ..))) ih.2⟩
    split
    · omega
    · exact remainder_le _ _ _ _ ih.1 pos bounded
  | fee _ _ _ ih => exact ⟨Nat.le_trans (Nat.sub_le ..) ih.1, ih.2⟩
  | copy _ ih => exact ih

/-- Follow the requested book independently of the snapshot's book. -/
inductive Total : Nat → Prop where
  | empty : Total 0
  | mint {t} : Total t → (a q s : Nat) → a < limit - t → Total (t + credit a q s)
  | debit {t} : Total t → (d : Nat) → d ≤ t → Total (t - d)
  | copy {t} : Total t → Total t

theorem Total.bound {t} (h : Total t) : t < limit := by
  induction h with
  | empty => decide
  | mint _ a q s guard ih => have := credit_le_added a q s; omega
  | debit _ _ _ ih => omega
  | copy _ ih => exact ih

end Inv03.OperandCaps

#print axioms Inv03.OperandCaps.Snapshot.bounds
#print axioms Inv03.OperandCaps.Total.bound
