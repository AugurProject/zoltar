import Lean

namespace Inv50.Current

/-- Ceiling of a nonnegative rational in the denomination of its numerator. -/
def rounded (n d : Nat) := n / d + if n % d = 0 then 0 else 1

theorem rounding (n d : Nat) (hd : 0 < d) :
    n ≤ rounded n d * d ∧ rounded n d * d < n + d ∧
    (rounded n d * d ≤ n ↔ n % d = 0) := by
  have split := Nat.mod_add_div n d
  rw [Nat.mul_comm d] at split
  have rem := Nat.mod_lt n hd
  unfold rounded
  split <;> simp_all [Nat.add_mul] <;> omega

/-- The later charge covers a positive reference charge above the configured
    minimum exactly when its numerator clears the preceding whole-unit boundary. -/
theorem covers_charge (n d minimum previous : Nat) (hd : 0 < d) (above : minimum < previous) :
    previous ≤ max minimum (rounded n d) ↔ (previous - 1) * d < n := by
  obtain ⟨floor, upper, _⟩ := rounding n d hd
  have pred : (previous - 1) * d + d = previous * d := by
    rw [← Nat.succ_mul, show (previous - 1).succ = previous by omega]
  constructor
  · intro cover
    have le : previous ≤ rounded n d := by omega
    have := Nat.mul_le_mul_right d le
    omega
  · intro cleared
    by_cases enough : previous ≤ rounded n d
    · exact Nat.le_trans enough (Nat.le_max_right ..)
    · have le : rounded n d ≤ previous - 1 := by omega
      have := Nat.mul_le_mul_right d le
      omega

/-- Converting to whole units once per period costs at most as much as
    rounding each successive second in the same denomination. -/
theorem period_vs_rounded_seconds (n seconds d : Nat) (hd : 0 < d) :
    rounded (n * seconds) d ≤ rounded n d * seconds := by
  have budget := Nat.mul_le_mul_right seconds (rounding n d hd).1
  rw [Nat.mul_right_comm (rounded n d) d seconds] at budget
  have upper := (rounding (n * seconds) d hd).2.1
  by_cases le : rounded (n * seconds) d ≤ rounded n d * seconds
  · exact le
  · have gap := Nat.mul_le_mul_right d (show rounded n d * seconds + 1 ≤ rounded (n * seconds) d by omega)
    rw [Nat.add_mul, Nat.one_mul] at gap
    omega

/-- Excess numerator introduced by taking the ceiling in the chosen unit. -/
def excess (n d : Nat) := rounded n d * d - n

/-- At a unit conversion index, the comparison between a whole-period raw
    charge and scaled per-second charges depends on both rounding excesses. -/
theorem scaled_period_comparison (n seconds scale d : Nat) (hd : 0 < d) :
    rounded (n * seconds) d * scale ≤ rounded (n * scale) d * seconds ↔
      excess (n * seconds) d * scale ≤ excess (n * scale) d * seconds := by
  have split (k : Nat) : rounded k d * d = k + excess k d := by
    unfold excess
    have := (rounding k d hd).1
    omega
  have lhs := congrArg (· * scale) (split (n * seconds))
  have rhs := congrArg (· * seconds) (split (n * scale))
  simp only [Nat.add_mul, Nat.mul_right_comm _ d, Nat.mul_right_comm n scale seconds] at lhs rhs
  constructor
  · intro h
    have := Nat.mul_le_mul_right d h
    omega
  · intro h
    exact Nat.le_of_mul_le_mul_right (by omega : rounded (n * seconds) d * scale * d ≤
      rounded (n * scale) d * seconds * d) hd

/-- If the scaled per-second charge divides exactly, only an exactly
    divisible raw period charge can be no faster in the same units. -/
theorem exact_scaled_second (n seconds scale d : Nat) (hd : 0 < d) (hs : 0 < scale)
    (integral : n * scale % d = 0) :
    rounded (n * seconds) d * scale ≤ rounded (n * scale) d * seconds ↔
      n * seconds % d = 0 := by
  have zero : excess (n * scale) d = 0 :=
    Nat.sub_eq_zero_of_le ((rounding _ _ hd).2.2.mpr integral)
  rw [scaled_period_comparison _ _ _ _ hd, zero, Nat.zero_mul, Nat.le_zero,
    Nat.mul_eq_zero, or_iff_left (by omega : scale ≠ 0)]
  exact Nat.sub_eq_zero_iff_le.trans (rounding _ _ hd).2.2

end Inv50.Current
