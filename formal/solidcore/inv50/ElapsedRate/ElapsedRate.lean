import PeriodFee

namespace Inv50.ElapsedRate
open Current (rounded rounding)

-- n/d is the configured ideal rate in raw collateral per second.
-- A period charge rounded up is released by an independent raw-unit floor.
theorem elapsed_envelope (n d period t : Nat) (hd : 0 < d) (hp : 0 < period)
    (within : t ≤ period) :
    let fee := rounded (n*period) d
    n*t/d ≤ fee*t/period ∧ fee*t/period ≤ rounded (n*t) d := by
  let f := rounded (n*period) d
  obtain ⟨floorFee, ceilFee, _⟩ := rounding (n*period) d hd
  change n*period ≤ f*d at floorFee
  change f*d < n*period+d at ceilFee
  have low := Nat.div_mul_le_self (n*t) d
  have low' : n*t/d*period*d ≤ f*t*d := by
    calc
      n*t/d*period*d = n*t/d*d*period := Nat.mul_right_comm ..
      _ ≤ n*t*period := Nat.mul_le_mul_right _ low
      _ = n*period*t := Nat.mul_right_comm ..
      _ ≤ f*d*t := Nat.mul_le_mul_right _ floorFee
      _ = f*t*d := Nat.mul_right_comm ..
  refine ⟨(Nat.le_div_iff_mul_le hp).mpr (Nat.le_of_mul_le_mul_right low' hd), ?_⟩
  change f*t/period ≤ rounded (n*t) d
  by_cases zero : t = 0
  · simp [zero]
  have upper : f*t/period*d < n*t+d := by
    apply Nat.lt_of_mul_lt_mul_right (?_ : f*t/period*d*period < (n*t+d)*period)
    calc
      f*t/period*d*period = f*t/period*period*d := Nat.mul_right_comm ..
      _ ≤ f*t*d := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
      _ = f*d*t := Nat.mul_right_comm ..
      _ < (n*period+d)*t := Nat.mul_lt_mul_of_pos_right ceilFee (Nat.pos_of_ne_zero zero)
      _ ≤ (n*t+d)*period := by
        rw [Nat.add_mul, Nat.add_mul, Nat.mul_right_comm n]
        exact Nat.add_le_add_left (Nat.mul_le_mul_left d within) _
  have covered := (rounding (n*t) d hd).1
  by_cases result : f*t/period ≤ rounded (n*t) d
  · exact result
  have strict : rounded (n*t) d + 1 ≤ f*t/period := by omega
  have mult := Nat.mul_le_mul_right d strict
  rw [Nat.add_mul, Nat.one_mul] at mult
  omega

/-- At every observation, a cumulative raw release lies below the unrounded
    annual-rate line precisely when the original period charge was integral. -/
theorem ideal_order (n d p : Nat) (hd : 0 < d) (hp : 0 < p) :
    (∀ t, t ≤ p → rounded (n*p) d*t/p*d ≤ n*t) ↔ n*p%d = 0 := by
  constructor
  · intro order
    have last := order p (Nat.le_refl p)
    rw [Nat.mul_div_cancel _ hp] at last
    exact (rounding (n*p) d hd).2.2.mp last
  · intro integral t _
    have cover := (rounding (n*p) d hd).2.2.mpr integral
    apply Nat.le_of_mul_le_mul_right _ hp
    calc
      rounded (n*p) d*t/p*d*p = rounded (n*p) d*t/p*p*d := Nat.mul_right_comm ..
      _ ≤ rounded (n*p) d*t*d := Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)
      _ = rounded (n*p) d*d*t := Nat.mul_right_comm ..
      _ ≤ n*p*t := Nat.mul_le_mul_right _ cover
      _ = n*t*p := Nat.mul_right_comm ..

/-- A shared release numerator may begin at any integer residue below its
    period. This criterion is exact uniformly over the possible residues. -/
theorem shared_order (fee p rate scale : Nat) (hp : 0 < p) (hs : 0 < scale) :
    (∀ t, t ≤ p → ∀ phase, phase < p → (phase+fee*t)/p ≤ rate*t/scale) ↔
      fee ≤ p*(rate/scale) := by
  constructor
  · intro order
    have atOne := order 1 hp (p-1) (by omega)
    rw [Nat.mul_one, Nat.mul_one] at atOne
    have lt := (Nat.div_lt_iff_lt_mul hp).mp (Nat.lt_succ_of_le atOne)
    rw [Nat.succ_mul, Nat.mul_comm (rate/scale)] at lt
    omega
  · intro fits t _ phase phaseLt
    have whole : (phase + fee*t)/p ≤ rate/scale*t := by
      apply Nat.lt_succ_iff.mp
      apply (Nat.div_lt_iff_lt_mul hp).mpr
      rw [Nat.succ_mul]
      have m := Nat.mul_le_mul_right t fits
      rw [Nat.mul_comm p, Nat.mul_right_comm (rate/scale)] at m
      omega
    apply Nat.le_trans whole
    apply (Nat.le_div_iff_mul_le hs).mpr
    rw [Nat.mul_right_comm]
    exact Nat.mul_le_mul_right _ (Nat.div_mul_le_self ..)

/-- The extra raw unit from the shared numerator is determined by the two
    residues at this observation. Older streams may have any funded amounts. -/
theorem marginal (prior add period : Nat) (hp : 0 < period) :
    (prior+add)/period-prior/period =
      add/period + (if period ≤ prior%period + add%period then 1 else 0) := by
  have cancel (k a b : Nat) : k+(a+b)-a = b+k := by omega
  have split := Nat.div_add_mod prior period
  have split' := Nat.div_add_mod add period
  have r := Nat.mod_lt prior hp
  have r' := Nat.mod_lt add hp
  have combined : prior+add = (prior%period+add%period) + (prior/period+add/period)*period := by
    rw [Nat.add_mul, Nat.mul_comm (prior/period), Nat.mul_comm (add/period)]
    omega
  rw [combined, Nat.add_mul_div_right _ _ hp]
  by_cases overflow : period ≤ prior%period+add%period
  · have one : (prior%period+add%period)/period = 1 := by
      apply Nat.le_antisymm
      · apply Nat.lt_succ_iff.mp
        apply (Nat.div_lt_iff_lt_mul hp).mpr
        omega
      · exact (Nat.le_div_iff_mul_le hp).mpr (by simpa using overflow)
    rw [one, ite_eq_left overflow, cancel]
  · rw [Nat.div_eq_of_lt (by omega : prior%period+add%period < period), ite_eq_right overflow, cancel]

/-- The public purchase quote caps the basis at the smaller raw input and
    applies its minimum after taking the period ceiling. At every elapsed
    second, the isolated purchase is between the elapsed holding-rate floor
    and ceiling. The marginal pooled release adds exactly its residue bit. -/
theorem source_envelope (cash principal bps period minimum elapsed older : Nat)
    (hp : 0 < period) :
    let n := min cash principal*bps
    let d := 10000*(365*86400)
    let t := min elapsed period
    let fee := max minimum (rounded (n*period) d)
    minimum < fee →
      n*t/d ≤ fee*t/period ∧ fee*t/period ≤ rounded (n*t) d ∧
      (older+fee*t)/period-older/period =
        fee*t/period + (if period ≤ older%period+(fee*t)%period then 1 else 0) := by
  dsimp only
  intro above
  have bound : minimum ≤ rounded (min cash principal*bps*period) (10000*(365*86400)) := by omega
  rw [Nat.max_eq_right bound]
  have env := elapsed_envelope (min cash principal*bps) (10000*(365*86400)) period (min elapsed period)
    (by decide) hp (Nat.min_le_right ..)
  exact ⟨env.1, env.2, marginal _ _ _ hp⟩

end Inv50.ElapsedRate

#print axioms Inv50.ElapsedRate.elapsed_envelope
#print axioms Inv50.ElapsedRate.ideal_order
#print axioms Inv50.ElapsedRate.shared_order

#print axioms Inv50.ElapsedRate.marginal
#print axioms Inv50.ElapsedRate.source_envelope
