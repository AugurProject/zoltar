import PeriodFee

namespace Inv50.HoldingRate
open Current (rounded rounding)

abbrev Store := Nat → Nat

def save (s : Store) (id value : Nat) : Store :=
  fun query => if query = id then value else s query

/-- Only the stored principal field is projected. A copied or inherited
root selects an existing snapshot. Rollback restores the opening store. -/
inductive History : Store → Prop where
  | init : History (fun _ => 0)
  | mint {s} (prior : History s) (src dst added : Nat)
      (fits : s src + added < 2^128) : History (save s dst (s src + added))
  | redeem {s} (prior : History s) (src dst shares burned : Nat)
      (positive : 0 < shares) (bounded : burned ≤ shares) :
      History (save s dst (rounded (s src * (shares - burned)) shares))
  | copy {s} (prior : History s) (src dst : Nat) : History (save s dst (s src))
  | frame {s} (prior : History s) : History s

private theorem ceiling_le {n d k : Nat} (hd : 0 < d) (budget : n ≤ k * d) :
    rounded n d ≤ k := by
  have upper := (rounding n d hd).2.1
  apply Classical.byContradiction
  intro h
  have gap := Nat.mul_le_mul_right d (show k + 1 ≤ rounded n d by omega)
  rw [Nat.add_mul, Nat.one_mul] at gap
  omega

theorem principal_bound {s : Store} (reachable : History s) (id : Nat) :
    s id < 2^128 := by
  induction reachable generalizing id with
  | init => exact (by decide : 0 < 2^128)
  | mint _ _ _ _ fits ih => simp only [save]; split <;> first | exact fits | apply ih
  | redeem _ src dst shares burned positive _ ih =>
    simp only [save]
    split
    · exact Nat.lt_of_le_of_lt (ceiling_le positive (Nat.mul_le_mul_left _ (Nat.sub_le ..))) (ih src)
    · exact ih id
  | copy _ src dst ih =>
    simp only [save]; split <;> apply ih
  | frame _ ih => exact ih id

def denominator : Nat := 10000 * (365 * 86400)

def rate (principal bps : Nat) := rounded (principal * bps) denominator

/-- Apply the uint128 narrowing at the actual scaled principal read.
The upper bound is attained by the arithmetic at maximum principal and BPS. -/
theorem quoted_rate {s : Store} (reachable : History s) (id bps : Nat) (annual : bps ≤ 10000) :
    rate (s id) bps ≤ rounded ((2^128 - 1) * 10000) denominator ∧
    rate (s id) bps % 2^128 = rate (s id) bps := by
  have cap := principal_bound reachable id
  have inputs := Nat.mul_le_mul (show s id ≤ 2^128 - 1 by omega) annual
  have bound := ceiling_le (by decide : 0 < denominator)
    (Nat.le_trans inputs (rounding ((2^128 - 1) * 10000) denominator (by decide)).1)
  exact ⟨bound, Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt bound (by decide))⟩

/-- Comparison of whole-unit cumulative releases in an isolated purchase
stream and a continuously funded holding stream with unit conversion index,
zero opening carry, and matched elapsed seconds. -/
theorem whole_period_iff (fee period scaledRate scale : Nat)
    (duration : 0 < period) (units : 0 < scale) :
    (∀ t, t ≤ period → fee * t / period ≤ scaledRate * t / scale) ↔
      fee * scale ≤ scaledRate * period := by
  constructor
  · intro covers
    have last := covers period (Nat.le_refl period)
    rw [Nat.mul_div_cancel _ duration] at last
    exact (Nat.le_div_iff_mul_le units).mp last
  · intro order t _
    apply (Nat.le_div_iff_mul_le units).mpr
    apply Nat.le_of_mul_le_mul_right _ duration
    calc
      fee * t / period * scale * period
          = fee * t / period * period * scale := Nat.mul_right_comm ..
      _ ≤ fee * t * scale := Nat.mul_le_mul_right scale (Nat.div_mul_le_self ..)
      _ = fee * scale * t := Nat.mul_right_comm ..
      _ ≤ scaledRate * period * t := Nat.mul_le_mul_right t order
      _ = scaledRate * t * period := Nat.mul_right_comm ..

theorem holding_comparison {s : Store} (reachable : History s) (id bps fee period : Nat)
    (annual : bps ≤ 10000) (duration : 0 < period) :
    let installed := rate (s id) bps % 2^128
    (∀ t, t ≤ period → fee * t / period ≤ installed * t / 10^9) ↔
      fee * 10^9 ≤ rate (s id) bps * period := by
  dsimp only
  rw [(quoted_rate reachable id bps annual).2]
  exact whole_period_iff _ _ _ _ duration (by decide)

/-- Above the minimum, when the raw charge basis and scaled holding
principal denote the same principal at a unit index, only the rounding
excesses decide coverage for every elapsed second of the period. -/
theorem matched_principal {s : Store} (reachable : History s) (id basis bps period minimum : Nat)
    (same : s id = basis * 10^9) (annual : bps ≤ 10000) (duration : 0 < period)
    (above : minimum < rounded (basis * bps * period) denominator) :
    let fee := max minimum (rounded (basis * bps * period) denominator)
    let installed := rate (s id) bps % 2^128
    (∀ t, t ≤ period → fee * t / period ≤ installed * t / 10^9) ↔
      Current.excess (basis * bps * period) denominator * 10^9 ≤
      Current.excess (basis * bps * 10^9) denominator * period := by
  dsimp only
  rw [Nat.max_eq_right (Nat.le_of_lt above)]
  apply Iff.trans (holding_comparison reachable id bps _ period annual duration)
  rw [same]
  unfold rate
  rw [Nat.mul_right_comm basis (10^9) bps]
  exact Current.scaled_period_comparison _ _ _ _ (by decide)

-- At the sharp arithmetic endpoint the old 96-bit cast would lose information.
example : 2^96 ≤ rate (2^128 - 1) 10000 ∧
    rate (2^128 - 1) 10000 % 2^128 = rate (2^128 - 1) 10000 := by decide

end Inv50.HoldingRate

#print axioms Inv50.HoldingRate.principal_bound
#print axioms Inv50.HoldingRate.quoted_rate
#print axioms Inv50.HoldingRate.whole_period_iff
#print axioms Inv50.HoldingRate.holding_comparison

#print axioms Inv50.HoldingRate.matched_principal
