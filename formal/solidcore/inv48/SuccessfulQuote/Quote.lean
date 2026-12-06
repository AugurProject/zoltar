import Inv32Rounding
import Inv48Minimum
import SourceConstants

namespace Inv48.SuccessfulQuote
set_option maxRecDepth 65536

open Inv32Division (R divideLimbs divideLimbs_correct)
open Inv48.CurrentFunding (scale percentagePrecision)

abbrev Word := Fin R

def liquidation (p u : Nat) : Nat :=
  p * percentagePrecision / (percentagePrecision + u)

theorem liquidationFits (p u : Word) : liquidation p u < R := by
  apply Nat.lt_of_le_of_lt _ p.isLt
  apply Nat.div_le_of_le_mul
  rw [Nat.mul_comm p.val percentagePrecision]
  exact Nat.mul_le_mul_right p.val (Nat.le_add_right percentagePrecision u.val)

theorem liquidation_exec (p u : Word) (hu : u.val < percentagePrecision) :
    divideLimbs (p.val * percentagePrecision) (percentagePrecision + u.val) =
      some (liquidation p u) := by
  have den : percentagePrecision + u.val < R := by
    apply Nat.lt_trans _ (show 20000000 < R by decide)
    unfold percentagePrecision at *
    omega
  have dnz : percentagePrecision + u.val ≠ 0 :=
    Nat.ne_of_gt (Nat.add_pos_left (show 0 < percentagePrecision by decide) _)
  have safe : ¬ (percentagePrecision + u.val = 0 ∨
      R ≤ p.val * percentagePrecision / (percentagePrecision + u.val)) :=
    not_or.mpr ⟨dnz, Nat.not_le.mpr (liquidationFits p u)⟩
  rw [divideLimbs_correct _ _ den, ite_eq_right safe]
  rfl

-- The potentially failing mulDiv call is replaced here by its verified result
-- after the uncertainty guard, using liquidation_exec.
def priceGate (p u : Word) : Option Unit :=
  if p.val = 0 ∨ u.val ≥ percentagePrecision ∨ liquidation p u = 0 then none
  else some ()

theorem priceGate_ok (p u : Word) :
    priceGate p u = some () ↔
      0 < p.val ∧ u.val < percentagePrecision ∧ 0 < liquidation p u := by
  unfold priceGate
  split
  · rename_i failed
    simp only [reduceCtorEq, false_iff]
    omega
  · rename_i passed
    simp only [true_iff]
    omega

def rounded (x : Word) (y : Nat) (_hy : y < R) (d : Word) : Option Nat :=
  Inv32Rounding.rounded x.val y d.val

theorem rounded_eq (x : Word) (y : Nat) (hy : y < R) (d : Word) :
    rounded x y hy d =
      if d.val = 0 ∨ R ≤ Inv03.ceilQuot (x.val * y) d.val then none
      else some (Inv03.ceilQuot (x.val * y) d.val) := by
  rw [rounded, Inv32Rounding.rounded_correct _ _ _ x.isLt hy d.isLt]
  by_cases h : d.val = 0
  · simp [h]
  have eq : x.val * y + d.val - 1 = x.val * y + (d.val - 1) := by omega
  simp [eq, Inv03.ceilQuot]

structure Reads where
  collateral : Option Word
  rep : Option Word

def getter (p u : Word) (reads : Reads) : Option Nat := do
  priceGate p u
  let c ← reads.collateral
  let r ← reads.rep
  let bound ← rounded r scale (by decide) p
  pure (max c.val bound)

theorem getter_iff (p u : Word) (reads : Reads) (m : Nat) :
    getter p u reads = some m ↔
      0 < p.val ∧ u.val < percentagePrecision ∧ 0 < liquidation p u ∧
      ∃ c r : Word, reads.collateral = some c ∧ reads.rep = some r ∧
        Inv03.ceilQuot (r.val * scale) p.val < R ∧ m = Inv48.minimum c.val r.val p.val := by
  have gate := priceGate_ok p u
  cases g : priceGate p u with
  | none =>
    have fail : ¬ (0 < p.val ∧ u.val < percentagePrecision ∧ 0 < liquidation p u) := by
      rw [← gate, g]
      simp
    constructor
    · simp [getter, g]
    · intro h
      exact False.elim (fail ⟨h.1, h.2.1, h.2.2.1⟩)
  | some ok =>
    cases ok
    obtain ⟨hp, hu, hl⟩ := gate.mp g
    cases C : reads.collateral <;> cases E : reads.rep <;>
      simp [getter, g, C, E, hp, hu, hl]
    rename_i c r
    rw [rounded_eq]
    by_cases fit : Inv03.ceilQuot (r.val * scale) p.val < R
    · simp [Nat.ne_of_gt hp, Nat.not_le.mpr fit, fit]
      exact eq_comm
    · simp [Nat.le_of_not_gt fit, fit]

theorem getter_reverts (p u : Word) (reads : Reads)
    (invalid : p.val = 0 ∨ liquidation p u = 0 ∨
      ∃ r : Word, reads.rep = some r ∧ R ≤ Inv03.ceilQuot (r.val * scale) p.val) :
    getter p u reads = none := by
  cases h : getter p u reads with
  | none => rfl
  | some m =>
    obtain ⟨hp, _, hl, c, r, _, rep, fit, _⟩ := (getter_iff p u reads m).mp h
    rcases invalid with zero | zero | ⟨other, readOther, overflow⟩
    · omega
    · omega
    · rw [rep] at readOther
      cases readOther
      omega

theorem getter_least (p u : Word) (reads : Reads) (m : Nat)
    (run : getter p u reads = some m) :
    ∃ c r : Word, reads.collateral = some c ∧ reads.rep = some r ∧ m < R ∧
      (∀ a, m ≤ a ↔ c.val ≤ a ∧ r.val * scale ≤ a * p.val) := by
  obtain ⟨hp, _, _, c, r, hc, hr, fit, output⟩ := (getter_iff p u reads m).mp run
  subst m
  exact ⟨c, r, hc, hr, max_lt c.isLt fit, fun a => Inv48.sufficient _ _ _ a hp⟩

theorem getter_monotone (p q u : Word) (reads : Reads) (lo hi : Nat)
    (low : getter p u reads = some lo) (high : getter q u reads = some hi)
    (rise : p.val ≤ q.val) : hi ≤ lo := by
  obtain ⟨hp, _, _, c, r, hc, hr, _, output⟩ := (getter_iff p u reads lo).mp low
  obtain ⟨_, _, _, c', r', hc', hr', _, output'⟩ := (getter_iff q u reads hi).mp high
  rw [hc] at hc'
  rw [hr] at hr'
  cases hc'
  cases hr'
  rw [output, output']
  exact Inv48.monotonePrice _ _ _ _ hp rise

end Inv48.SuccessfulQuote
