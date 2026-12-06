import HoldingRate

namespace Inv50.HoldingRate
open Current (rounded rounding)

/-- The opening scaled carry can participate in each cumulative holding
    observation. At most the same carry is available at the period end. -/
theorem coverage_with_carry (fee period scaledRate scale carry : Nat)
    (duration : 0 < period) (units : 0 < scale) :
    (∀ t, t ≤ period → fee * t / period ≤ (scaledRate * t + carry) / scale) ↔
      fee * scale ≤ scaledRate * period + carry := by
  constructor
  · intro covers
    have last := covers period (Nat.le_refl period)
    rw [Nat.mul_div_cancel _ duration] at last
    exact (Nat.le_div_iff_mul_le units).mp last
  · intro covers t within
    apply (Nat.le_div_iff_mul_le units).mpr
    apply Nat.le_of_mul_le_mul_right _ duration
    calc
      fee * t / period * scale * period
          = fee * t / period * period * scale := Nat.mul_right_comm ..
      _ ≤ fee * t * scale := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
      _ = fee * scale * t := Nat.mul_right_comm ..
      _ ≤ (scaledRate * period + carry) * t := Nat.mul_le_mul_right _ covers
      _ ≤ (scaledRate * t + carry) * period := by
        rw [Nat.add_mul, Nat.add_mul, Nat.mul_right_comm scaledRate]
        exact Nat.add_le_add_left (Nat.mul_le_mul_left carry within) _

/-- A nonempty book at a unit conversion index quotes the rounded
    increment. The saved principal includes both its prior and the increment. -/
theorem mint_covers_basis (cash prior increment bookUnits scale : Nat) (live : 0 < bookUnits)
    (units : 0 < scale)
    (covered : scale - 1 ≤ prior ∨ increment % scale = 0) :
    min cash (rounded (increment * bookUnits) (bookUnits * scale)) * scale ≤ prior + increment := by
  have raw : rounded (increment * bookUnits) (bookUnits * scale) = rounded increment scale := by
    rw [Nat.mul_comm bookUnits scale]
    simp [rounded, Nat.mul_div_mul_right _ _ live, Nat.mul_mod_mul_right, Nat.mul_eq_zero, Nat.ne_of_gt live]
  rw [raw]
  apply Nat.le_trans (Nat.mul_le_mul_right _ (Nat.min_le_right ..))
  obtain ⟨_, strict, exactWhen⟩ := rounding increment scale units
  rcases covered with offset | exactIncrement
  · omega
  · exact Nat.le_trans (exactWhen.mpr exactIncrement) (Nat.le_add_left ..)

/-- Underwriting at least the quoted raw basis in scaled principal leaves
    strictly less than one raw unit of purchase rounding unaccounted for. -/
theorem period_gap (basis principal bps period scale d : Nat)
    (units : 0 < scale) (den : 0 < d) (covers : basis * scale ≤ principal) :
    rounded (basis * bps * period) d * scale <
      rounded (principal * bps) d * period + scale := by
  have purchase := Nat.mul_lt_mul_of_pos_right (rounding (basis * bps * period) d den).2.1 units
  have holding := Nat.mul_le_mul_right period
    (Nat.le_trans (Nat.mul_le_mul_right bps covers) (rounding (principal * bps) d den).1)
  apply Nat.lt_of_mul_lt_mul_right (a := d)
  rw [Nat.add_mul] at purchase ⊢
  rw [Nat.mul_right_comm _ scale d, Nat.mul_right_comm _ period d, Nat.mul_comm scale d]
  rw [Nat.mul_right_comm (basis * bps) period scale, Nat.mul_right_comm basis bps scale] at purchase
  omega

/-- The least initial holding carry that covers every purchase prefix is
    a valid sub-unit remainder, for every covered principal. -/
theorem least_covering_carry (basis principal bps period scale d : Nat)
    (duration : 0 < period) (units : 0 < scale) (den : 0 < d) (covers : basis * scale ≤ principal) :
    let fee := rounded (basis * bps * period) d
    let r := rounded (principal * bps) d
    let least := fee * scale - r * period
    least < scale ∧ ∀ carry, (∀ t, t ≤ period → fee * t / period ≤ (r * t + carry) / scale) ↔
      least ≤ carry := by
  dsimp only
  have gap := period_gap basis principal bps period scale d units den covers
  refine ⟨by omega, fun carry => ?_⟩
  rw [coverage_with_carry _ _ _ _ _ duration units]
  omega

/-- Pointwise upper bound on the cumulative raw release. At expiry, the
    strict excess case is precisely one whole unit. -/
theorem release_bound {s : Store} (reachable : History s) (id basis bps period minimum carry : Nat)
    (principal : basis * 10^9 ≤ s id) (annual : bps ≤ 10000) (duration : 0 < period)
    (above : minimum < rounded (basis * bps * period) denominator) :
    let fee := max minimum (rounded (basis * bps * period) denominator)
    let installed := rate (s id) bps % 2^128
    (∀ t, t ≤ period → fee * t / period ≤ (installed * t + carry) / 10^9 + 1) ∧
    ((∃ t, t ≤ period ∧ (installed * t + carry) / 10^9 < fee * t / period) ↔
      fee = (installed * period + carry) / 10^9 + 1) := by
  dsimp only
  rw [Nat.max_eq_right (Nat.le_of_lt above), (quoted_rate reachable id bps annual).2]
  let fee := rounded (basis * bps * period) denominator
  let r := rate (s id) bps
  have gap : fee * 10^9 < r * period + 10^9 :=
    period_gap _ _ _ _ _ _ (by decide) (by decide) principal
  -- Lean 4.36: omega exceeds the recursion limit here; the bound follows directly from `gap`.
  have cap := (coverage_with_carry fee period r (10^9) (carry + 10^9) duration (by decide)).mpr
    (Nat.le_trans (Nat.le_of_lt gap) (Nat.add_le_add_left (Nat.le_add_left _ _) _))
  have bound (t : Nat) (within : t ≤ period) :
      fee * t / period ≤ (r * t + carry) / 10^9 + 1 := by
    simpa only [← Nat.add_assoc, Nat.add_div_right _ (by decide : 0 < 10^9)] using cap t within
  refine ⟨bound, ?_⟩
  change (∃ t, t ≤ period ∧ (r * t + carry) / 10^9 < fee * t / period) ↔ _
  constructor
  · rintro ⟨t, within, excess⟩
    have endBound := bound period (Nat.le_refl period)
    rw [Nat.mul_div_cancel _ duration] at endBound
    have tooSmall : ¬ fee ≤ (r * period + carry) / 10^9 := by
      intro cover
      have all := (coverage_with_carry fee period r (10^9) carry duration (by decide)).mpr
        ((Nat.le_div_iff_mul_le (by decide : 0 < 10^9)).mp cover)
      exact (Nat.not_lt_of_ge (all t within)) excess
    change fee = (r * period + carry) / 10^9 + 1
    omega
  · intro one
    refine ⟨period, Nat.le_refl _, ?_⟩
    rw [Nat.mul_div_cancel _ duration]
    change fee = (r * period + carry) / 10^9 + 1 at one
    omega

end Inv50.HoldingRate

#print axioms Inv50.HoldingRate.coverage_with_carry
#print axioms Inv50.HoldingRate.mint_covers_basis
#print axioms Inv50.HoldingRate.period_gap
#print axioms Inv50.HoldingRate.least_covering_carry
#print axioms Inv50.HoldingRate.release_bound
