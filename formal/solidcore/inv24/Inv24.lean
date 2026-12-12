import Std

set_option warningAsError true

namespace Inv24

def scale : Nat := 1000000
def ln2 : Nat := 693147
def duration : Nat := 4233600

-- Terms k = 2 through 15. After a zero term, all remaining terms are zero.
def expTail (remainder k term : Nat) : Nat → Nat
  | 0 => 0
  | fuel + 1 =>
    let next := term * remainder / (k * scale)
    next + expTail remainder (k + 1) next fuel

def expRemainder (r : Nat) : Nat := scale + r + expTail r 2 r 14

def expScaled (exponent : Nat) : Nat :=
  expRemainder (exponent - (exponent / ln2) * ln2) * 2 ^ (exponent / ln2)

structure Curve where
  bond : Nat
  threshold : Nat
  logRatio : Nat

def Curve.cost (p : Curve) (elapsed : Nat) : Nat :=
  if elapsed = 0 then p.bond
  else if elapsed = duration then p.threshold
  else min (p.bond * expScaled (p.logRatio * elapsed / duration) / scale) p.threshold

private theorem expTail_mono {r s a b : Nat} (hrs : r ≤ s) (hab : a ≤ b)
    (k fuel : Nat) : expTail r k a fuel ≤ expTail s k b fuel := by
  induction fuel generalizing k a b with
  | zero => simp [expTail]
  | succ fuel ih =>
    have hnext := Nat.div_le_div_right (Nat.mul_le_mul hab hrs) (c := k * scale)
    exact Nat.add_le_add hnext (ih hnext (k + 1))

private theorem expRemainder_mono {r s : Nat} (h : r ≤ s) :
    expRemainder r ≤ expRemainder s :=
  Nat.add_le_add (Nat.add_le_add_left h scale) (expTail_mono h h 2 14)

private theorem expRemainder_zero : expRemainder 0 = scale := by decide
private theorem expRemainder_seam : expRemainder (ln2 - 1) ≤ 2 * scale := by decide

private theorem expScaled_mono {x y : Nat} (hxy : x ≤ y) : expScaled x ≤ expScaled y := by
  have hx : x - x / ln2 * ln2 = x % ln2 := by
    have := Nat.mod_add_div x ln2
    rw [Nat.mul_comm ln2] at this
    omega
  have hy : y - y / ln2 * ln2 = y % ln2 := by
    have := Nat.mod_add_div y ln2
    rw [Nat.mul_comm ln2] at this
    omega
  unfold expScaled
  rw [hx, hy]
  have hdiv := Nat.div_le_div_right (c := ln2) hxy
  by_cases heq : x / ln2 = y / ln2
  · have hrem : x % ln2 ≤ y % ln2 := by
      have ha := Nat.mod_add_div x ln2
      have hb := Nat.mod_add_div y ln2
      rw [heq] at ha
      omega
    rw [heq]
    exact Nat.mul_le_mul_right _ (expRemainder_mono hrem)
  · have hrem : x % ln2 ≤ ln2 - 1 := by
      have := Nat.mod_lt x (by decide : 0 < ln2)
      omega
    have hpow : 2 ^ (x / ln2 + 1) ≤ 2 ^ (y / ln2) :=
      Nat.pow_le_pow_right (by decide) (by omega)
    have hbase := expRemainder_mono (Nat.zero_le (y % ln2))
    rw [expRemainder_zero] at hbase
    calc
      _ ≤ (2 * scale) * 2 ^ (x / ln2) :=
        Nat.mul_le_mul_right _ (Nat.le_trans (expRemainder_mono hrem) expRemainder_seam)
      _ = scale * 2 ^ (x / ln2 + 1) := by rw [Nat.pow_succ]; ac_rfl
      _ ≤ _ := Nat.mul_le_mul hbase hpow

theorem cost_monotone (p : Curve) (hparams : p.bond ≤ p.threshold)
    {a b : Nat} (hab : a ≤ b) (hb : b ≤ duration) : p.cost a ≤ p.cost b := by
  by_cases az : a = 0
  · subst a
    by_cases bz : b = 0
    · simp [bz]
    by_cases bt : b = duration
    · simpa [Curve.cost, bz, bt] using! hparams
    simp only [Curve.cost, bz, bt, ite_false]
    have hscale : scale ≤ expScaled (p.logRatio * b / duration) := by
      have := expScaled_mono (Nat.zero_le (p.logRatio * b / duration))
      exact Nat.le_trans (by decide : scale ≤ expScaled 0) this
    apply Nat.le_min.mpr
    refine ⟨?_, hparams⟩
    have hp := Nat.div_le_div_right (c := scale) (Nat.mul_le_mul_left p.bond hscale)
    simpa [Nat.mul_div_cancel _ (by decide : 0 < scale)] using hp
  · have bz : b ≠ 0 := by omega
    by_cases bt : b = duration
    · by_cases atEnd : a = duration
      · simp [atEnd, bt]
      · simpa [Curve.cost, az, atEnd, bt, show duration ≠ 0 by decide] using Nat.min_le_right _ p.threshold
    have atEnd : a ≠ duration := by omega
    simp only [Curve.cost, az, bz, atEnd, bt, ite_false]
    apply Nat.le_min.mpr
    refine ⟨Nat.le_trans (Nat.min_le_left _ _) ?_, Nat.min_le_right _ _⟩
    exact Nat.div_le_div_right (Nat.mul_le_mul_left _ (
      expScaled_mono (Nat.div_le_div_right (Nat.mul_le_mul_left _ hab))))

-- The two bounds and the midpoint are the Solidity search state.
def firstSecond (p : Curve) (target lo hi : Nat) : Nat :=
  if hi - lo > 1 then
    let mid := lo + (hi - lo) / 2
    if p.cost mid < target then firstSecond p target mid hi
    else firstSecond p target lo mid
  else hi
termination_by hi - lo
decreasing_by all_goals omega

theorem firstSecond_brackets (p : Curve) (target lo hi : Nat)
    (horder : lo < hi) (hlo : p.cost lo < target) (hhi : target ≤ p.cost hi) :
    let first := firstSecond p target lo hi
    lo < first ∧ first ≤ hi ∧ p.cost (first - 1) < target ∧ target ≤ p.cost first := by
  rw [firstSecond]
  split
  · rename_i hgap
    let mid := lo + (hi - lo) / 2
    change (let first := if p.cost mid < target then firstSecond p target mid hi
      else firstSecond p target lo mid
      ; lo < first ∧ first ≤ hi ∧ p.cost (first - 1) < target ∧ target ≤ p.cost first)
    have hlm : lo < mid := by dsimp [mid]; omega
    have hmh : mid < hi := by dsimp [mid]; omega
    split
    · rename_i ht
      obtain ⟨hleft, hright, hprev, hnext⟩ :=
        firstSecond_brackets p target mid hi hmh ht hhi
      exact ⟨Nat.lt_trans hlm hleft, hright, hprev, hnext⟩
    · rename_i ht
      obtain ⟨hleft, hright, hprev, hnext⟩ :=
        firstSecond_brackets p target lo mid hlm hlo (Nat.le_of_not_gt ht)
      exact ⟨hleft, Nat.le_trans hright (Nat.le_of_lt hmh), hprev, hnext⟩
  · rename_i hgap
    have heq : hi - 1 = lo := by omega
    exact ⟨horder, Nat.le_refl _, by simpa [heq] using hlo, hhi⟩
termination_by hi - lo
decreasing_by all_goals omega

def Curve.finalityElapsed (p : Curve) (median : Nat) : Nat :=
  if median < p.bond then 0
  else if median ≥ p.threshold then duration
  else firstSecond p (median + 1) 0 duration - 1

theorem crossing (p : Curve) (median : Nat)
    (hl : p.bond ≤ median) (hh : median < p.threshold) :
    let t := p.finalityElapsed median
    t < duration ∧ p.cost t ≤ median ∧ median < p.cost (t + 1) := by
  have ⟨hpos, hu, hprev, hnext⟩ :=
    firstSecond_brackets p (median + 1) 0 duration (by decide)
      (by simp [Curve.cost]; omega)
      (by simpa [Curve.cost, show duration ≠ 0 by decide] using! hh)
  have heq : firstSecond p (median + 1) 0 duration - 1 + 1 =
      firstSecond p (median + 1) 0 duration := by omega
  simp only [Curve.finalityElapsed, ite_eq_right (Nat.not_lt.mpr hl), ite_eq_right (Nat.not_le.mpr hh), heq]
  exact ⟨by omega, by omega, by omega⟩

theorem lastOpen (p : Curve) (median : Nat)
    (hl : p.bond ≤ median) (hh : median < p.threshold) {s : Nat} (hs : s ≤ duration) :
    p.cost s ≤ median ↔ s ≤ p.finalityElapsed median := by
  obtain ⟨ht, hleft, hright⟩ := crossing p median hl hh
  have hparams := Nat.le_trans hl (Nat.le_of_lt hh)
  constructor
  · intro hopen
    by_cases h : s ≤ p.finalityElapsed median
    · exact h
    · have := cost_monotone p hparams (show p.finalityElapsed median + 1 ≤ s by omega) hs
      omega
  · intro h
    exact Nat.le_trans (cost_monotone p hparams h (Nat.le_of_lt ht)) hleft

-- With Solidity's exponent guard the shift has the same value as Nat multiplication.
theorem guarded_shift_fits (exponent : Nat) (hq : exponent / ln2 < 235) :
    expScaled exponent < 2 ^ 256 := by
  have hr : exponent - exponent / ln2 * ln2 ≤ ln2 - 1 := by
    have hmod := Nat.mod_add_div exponent ln2
    rw [Nat.mul_comm ln2] at hmod
    have := Nat.mod_lt exponent (by decide : 0 < ln2)
    omega
  have hp : 2 ^ (exponent / ln2) ≤ 2 ^ 234 :=
    Nat.pow_le_pow_right (by decide) (by omega)
  exact Nat.lt_of_le_of_lt
    (Nat.mul_le_mul (Nat.le_trans (expRemainder_mono hr) expRemainder_seam) hp) (by decide)

-- The verifier checks Invalid first, Yes second, and returns No otherwise.
def medianBalance (invalid yes no : Nat) : Nat :=
  if (yes ≤ invalid ∧ invalid ≤ no) ∨ (no ≤ invalid ∧ invalid ≤ yes) then invalid
  else if (invalid ≤ yes ∧ yes ≤ no) ∨ (no ≤ yes ∧ yes ≤ invalid) then yes
  else no

theorem median_ordered (low middle high : Nat) (hl : low ≤ middle) (hh : middle ≤ high) :
    medianBalance low middle high = middle ∧ medianBalance low high middle = middle ∧
    medianBalance middle low high = middle ∧ medianBalance middle high low = middle ∧
    medianBalance high low middle = middle ∧ medianBalance high middle low = middle := by
  unfold medianBalance
  repeat' constructor
  all_goals split <;> first | omega | split <;> omega

theorem excess_independent (p : Curve) (i y n i' y' n' : Nat)
    (h : medianBalance i y n = medianBalance i' y' n') :
    p.finalityElapsed (medianBalance i y n) = p.finalityElapsed (medianBalance i' y' n') := by
  rw [h]

theorem below_bond (p : Curve) {m : Nat} (h : m < p.bond) : p.finalityElapsed m = 0 := by
  simp [Curve.finalityElapsed, h]

theorem at_or_above_threshold (p : Curve) {m : Nat}
    (hparams : p.bond ≤ p.threshold) (h : p.threshold ≤ m) :
    p.finalityElapsed m = duration := by
  simp [Curve.finalityElapsed, Nat.not_lt.mpr (Nat.le_trans hparams h), h]

theorem bond_endpoint (p : Curve) : p.cost 0 = p.bond := by
  rfl

theorem threshold_endpoint (p : Curve) : p.cost duration = p.threshold := by
  simp [Curve.cost, show duration ≠ 0 by decide]

-- The public inverse uses a different lower comparator from last-open.
def Curve.inverse (p : Curve) (target : Nat) : Nat :=
  if target ≤ p.bond then 0
  else if p.threshold ≤ target then duration
  else firstSecond p target 0 duration

theorem inverse_endpoints (p : Curve) (target : Nat) :
    (target ≤ p.bond → p.inverse target = 0) ∧
    (p.bond < target → p.threshold ≤ target → p.inverse target = duration) := by
  constructor
  · intro h
    simp [Curve.inverse, h]
  · intro hl hh
    simp [Curve.inverse, Nat.not_le.mpr hl, hh]

-- The elapsed-clock wrapper differs at zero and saturates at the upper endpoint.
def Curve.clockCost (p : Curve) (elapsed : Int) : Nat :=
  if elapsed ≤ 0 then 0
  else if elapsed ≥ (duration : Int) then p.threshold
  else p.cost elapsed.toNat

theorem clock_endpoints (p : Curve) (elapsed : Int) :
    (elapsed ≤ 0 → p.clockCost elapsed = 0) ∧
    ((duration : Int) ≤ elapsed → p.clockCost elapsed = p.threshold) := by
  constructor
  · intro h
    simp [Curve.clockCost, h]
  · intro h
    have hn : ¬elapsed ≤ 0 := by
      have : (0 : Int) < (duration : Int) := by decide
      omega
    simp [Curve.clockCost, hn, h]

def refresh (p : Curve) (oldMedian oldElapsed currentMedian : Nat) : Nat :=
  if currentMedian = oldMedian then oldElapsed else p.finalityElapsed currentMedian

theorem refresh_current (p : Curve) (oldMedian oldElapsed currentMedian : Nat)
    (hcache : oldElapsed = p.finalityElapsed oldMedian) :
    refresh p oldMedian oldElapsed currentMedian = p.finalityElapsed currentMedian := by
  unfold refresh
  split
  · rename_i h
    rwa [h]
  · rfl

/-- `_fixedQuestionEndDate`: the stored security-pool final-after time, or the branch anchor
    `securityPoolTimeForNative(universe, 0)` when none is stored, translated to native time
    by the pool clock `toNative`. -/
def fixedQuestionEndDate (finalAfter anchor : Nat) (toNative : Nat → Nat) : Nat :=
  toNative (if finalAfter = 0 then anchor else finalAfter)

theorem fixed_question_dates (finalAfter anchor : Nat) (toNative : Nat → Nat) :
    fixedQuestionEndDate 0 anchor toNative = toNative anchor ∧
    (finalAfter ≠ 0 → fixedQuestionEndDate finalAfter anchor toNative = toNative finalAfter) := by
  constructor
  · rfl
  · intro h
    simp [fixedQuestionEndDate, h]

-- fixedEnd carries the value returned by _fixedQuestionEndDate when the outcome is fixed.
def endDate (p : Curve) (activation cachedElapsed : Nat) (localNonDecision : Option Nat)
    (continuation : Bool) (resumedAt : Nat) (forkElapsed : Int) (fixedEnd : Option Nat) : Nat :=
  if p.bond = 0 then 2 ^ 256 - 1
  else match localNonDecision with
    | some timestamp => timestamp
    | none =>
      if continuation then
        if resumedAt = 0 then 2 ^ 256 - 1
        else match fixedEnd with
          | some deadline => deadline
          | none =>
            if (cachedElapsed : Int) ≤ forkElapsed then resumedAt
            else resumedAt + ((cachedElapsed : Int) - forkElapsed).toNat
      else activation + cachedElapsed

theorem ordinary_deadline (p : Curve) (activation cachedElapsed m : Nat)
    (hstarted : p.bond ≠ 0) (hcache : cachedElapsed = p.finalityElapsed m) :
    endDate p activation cachedElapsed none false 0 0 none = activation + p.finalityElapsed m := by
  simp [endDate, hstarted, hcache]

theorem deadline_exceptions (p : Curve) (activation cachedElapsed resumedAt stamp : Nat)
    (forkElapsed : Int) :
    (p.bond = 0 → endDate p activation cachedElapsed none false 0 0 none = 2 ^ 256 - 1) ∧
    (p.bond ≠ 0 → endDate p activation cachedElapsed (some stamp) true 0 forkElapsed none = stamp) ∧
    (p.bond ≠ 0 → endDate p activation cachedElapsed none true 0 forkElapsed (some stamp) = 2 ^ 256 - 1) ∧
    (p.bond ≠ 0 → resumedAt ≠ 0 →
      endDate p activation cachedElapsed none true resumedAt forkElapsed (some stamp) = stamp) ∧
    (p.bond ≠ 0 → resumedAt ≠ 0 → (cachedElapsed : Int) ≤ forkElapsed →
      endDate p activation cachedElapsed none true resumedAt forkElapsed none = resumedAt) := by
  repeat' constructor <;> intros <;> simp_all [endDate]

theorem ordinary_deadline_excess_independent (p : Curve) (activation m firstCache secondCache : Nat)
    (hstarted : p.bond ≠ 0) (hfirst : firstCache = p.finalityElapsed m)
    (hsecond : secondCache = p.finalityElapsed m) :
    endDate p activation firstCache none false 0 0 none =
      endDate p activation secondCache none false 0 0 none := by
  rw [ordinary_deadline p activation firstCache m hstarted hfirst,
    ordinary_deadline p activation secondCache m hstarted hsecond]

theorem ordinary_deadline_crossing (p : Curve) (activation cachedElapsed median : Nat)
    (hstarted : p.bond ≠ 0) (hcache : cachedElapsed = p.finalityElapsed median)
    (hl : p.bond ≤ median) (hh : median < p.threshold) :
    let t := endDate p activation cachedElapsed none false 0 0 none - activation
    t < duration ∧ p.cost t ≤ median ∧ median < p.cost (t + 1) := by
  rw [ordinary_deadline p activation cachedElapsed median hstarted hcache, Nat.add_sub_cancel_left]
  exact crossing p median hl hh

-- Coordinates exercised by attritionMath.test.ts. The initialized scaled logs
-- in these two cases are 2 and 0, respectively.
private def smallCurve : Curve := ⟨10^18, 10^18 + 4 * 10^12, 2⟩
private def zeroLogCurve : Curve := ⟨10^18, 10^18 + 10^12, 0⟩

example : smallCurve.cost (duration / 2 - 1) = 10^18 ∧
    smallCurve.cost (duration / 2) = 10^18 + 10^12 := by decide
#guard smallCurve.inverse (10^18 + 10^12) == duration / 2
#guard zeroLogCurve.finalityElapsed (10^18 + 1) == duration - 1
#guard zeroLogCurve.inverse (10^18 + 1) == duration

#print axioms crossing
#print axioms lastOpen
#print axioms guarded_shift_fits
#print axioms median_ordered
#print axioms excess_independent
#print axioms refresh_current
#print axioms ordinary_deadline_excess_independent
#print axioms ordinary_deadline_crossing
#print axioms fixed_question_dates
#print axioms clock_endpoints
#print axioms inverse_endpoints
#print axioms deadline_exceptions

end Inv24
