import Model

namespace Inv01.Current

theorem wordMax_value : wordMax = 2^256 - 1 := by decide

theorem zero_commitment_sentinel (r m : Nat) :
    maximumHealthyPriceAt bps scale r 0 m = some wordMax := rfl

-- OpenZeppelin compares the denominator with the high 256 product bits.
theorem mulDiv_overflow_guard {n d : Nat} (hd : 0 < d) :
    d ≤ n / (wordMax + 1) ↔ wordMax < n / d := by
  change d ≤ n / (wordMax + 1) ↔ wordMax + 1 ≤ n / d
  rw [Nat.le_div_iff_mul_le (Nat.succ_pos wordMax), Nat.le_div_iff_mul_le hd,
    Nat.mul_comm d (wordMax + 1)]

-- The floor overload runs first, then the rounding overload checks the increment.
theorem ceiling_overflow {n d : Nat} :
    wordMax < ceilDiv n d ↔
      wordMax < n / d ∨ (n / d = wordMax ∧ n % d ≠ 0) := by
  unfold ceilDiv
  split <;> omega

private theorem bps_pos : 0 < bps := by decide
private theorem scale_pos : 0 < scale := by decide

private theorem ceil_le {n d q : Nat} (hd : 0 < d) :
    ceilDiv n d ≤ q ↔ n ≤ q * d := by
  have split := Nat.div_add_mod' n d
  have rem := Nat.mod_lt n hd
  unfold ceilDiv
  split
  · rename_i exactDiv
    rw [exactDiv, Nat.add_zero] at split
    rw [Nat.add_zero]
    exact ⟨fun h => split ▸ Nat.mul_le_mul_right d h,
      fun h => Nat.le_of_mul_le_mul_right (split.symm ▸ h) hd⟩
  · rename_i inexact
    constructor
    · intro h
      have bound := Nat.mul_le_mul_right d h
      rw [Nat.add_mul, Nat.one_mul] at bound
      omega
    · intro h
      by_cases fit : n / d + 1 ≤ q
      · exact fit
      · have bound := Nat.mul_le_mul_right d (show q ≤ n / d by omega)
        omega

def forwardBase (k p : Nat) : Nat := ceilDiv (k * p) scale
def forwardSecurity (k p m : Nat) : Nat := ceilDiv (forwardBase k p * m) bps
def forward (k p m h : Nat) : Nat := ceilDiv (forwardSecurity k p m * h) bps

def adjusted (r h : Nat) : Nat := r * bps / h
def inverseBase (r m h : Nat) : Nat := adjusted r h * bps / m
def boundary (r k m h : Nat) : Nat := inverseBase r m h * scale / k

theorem rounded_iff {r k p m h : Nat} (hk : 0 < k) (hm : 0 < m) (hh : 0 < h) :
    forward k p m h ≤ r ↔ p ≤ boundary r k m h := by
  unfold forward forwardSecurity forwardBase boundary inverseBase adjusted
  rw [ceil_le bps_pos, ← Nat.le_div_iff_mul_le hh,
      ceil_le bps_pos, ← Nat.le_div_iff_mul_le hm, ceil_le scale_pos,
      Nat.mul_comm k p, ← Nat.le_div_iff_mul_le hk]

theorem forward_execution {k p m h : Nat} (hp : 0 < p) (hh : bps ≤ h) :
    requiredRep k p m h =
      if forwardBase k p ≤ wordMax ∧ forwardSecurity k p m ≤ wordMax ∧
        forward k p m h ≤ wordMax then some (forward k p m h) else none := by
  by_cases first : forwardBase k p ≤ wordMax <;>
    by_cases second : forwardSecurity k p m ≤ wordMax <;>
    simp [requiredRep, Nat.not_lt.mpr hh, Nat.ne_of_gt hp, up, checked,
      Nat.ne_of_gt bps_pos, Nat.ne_of_gt scale_pos, ← forwardBase.eq_def,
      ← forwardSecurity.eq_def, ← forward.eq_def, first, second] <;> rfl

theorem adjustment_fits {r h : Nat} (hr : r ≤ wordMax) (hh : bps ≤ h) :
    adjusted r h ≤ wordMax := by
  unfold adjusted
  exact Nat.le_trans ((Nat.div_le_iff_le_mul (Nat.lt_of_lt_of_le bps_pos hh)).2
    (by have positive := Nat.lt_of_lt_of_le bps_pos hh
        have bound := Nat.mul_le_mul_left r hh
        omega)) hr

private theorem inverse_execution_at {b a r k m h : Nat} (healthFits : r * b / h ≤ wordMax)
    (hk : 0 < k) (hm : 0 < m) (hh : 0 < h) :
    targetBoundaryAt b a r k m h =
      if (r * b / h) * b / m ≤ wordMax ∧ ((r * b / h) * b / m) * a / k ≤ wordMax
      then some (((r * b / h) * b / m) * a / k) else none := by
  by_cases first : (r * b / h) * b / m ≤ wordMax <;>
    simp [targetBoundaryAt, maximumHealthyPriceAt, repBackedAmountAt, down, checked,
      Nat.ne_of_gt hk, Nat.ne_of_gt hm, Nat.ne_of_gt hh, healthFits, first] <;> rfl

theorem inverse_execution {r k m h : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) :
    targetBoundary r k m h =
      if inverseBase r m h ≤ wordMax ∧ boundary r k m h ≤ wordMax
      then some (boundary r k m h) else none :=
  inverse_execution_at (adjustment_fits hr hh) hk hm (Nat.lt_of_lt_of_le bps_pos hh)

theorem inverse_overflow_iff {r k m h : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) :
    targetBoundary r k m h = none ↔
      wordMax < inverseBase r m h ∨ wordMax < boundary r k m h := by
  rw [inverse_execution hr hk hm hh]
  by_cases fits : inverseBase r m h ≤ wordMax ∧ boundary r k m h ≤ wordMax
  · simp [fits, Nat.not_lt.mpr fits.1, Nat.not_lt.mpr fits.2]
  · simp [fits]
    omega

theorem sufficient_iff {r k p m h last required : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) (hp : 0 < p)
    (inv : targetBoundary r k m h = some last)
    (quote : requiredRep k p m h = some required) :
    required ≤ r ↔ p ≤ last := by
  rw [inverse_execution hr hk hm hh] at inv
  rw [forward_execution hp hh] at quote
  split at inv <;> split at quote <;> simp_all only [Option.some.injEq, reduceCtorEq]
  rw [← inv, ← quote]
  exact rounded_iff hk hm (Nat.lt_of_lt_of_le bps_pos hh)

theorem healthy_iff {r k p m h last : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) (hp : 0 < p)
    (inv : targetBoundary r k m h = some last) :
    (∃ required, requiredRep k p m h = some required ∧ required ≤ r) ↔ p ≤ last := by
  constructor
  · rintro ⟨required, quote, fit⟩
    exact (sufficient_iff hr hk hm hh hp inv quote).mp fit
  · intro price
    rw [inverse_execution hr hk hm hh] at inv
    split at inv
    next fits =>
      have eq := Option.some.inj inv
      rw [← eq] at price
      have base : forwardBase k p ≤ inverseBase r m h := by
        apply (ceil_le scale_pos).2
        rw [Nat.mul_comm k p]
        exact (Nat.le_div_iff_mul_le hk).1 price
      have security : forwardSecurity k p m ≤ adjusted r h :=
        (ceil_le bps_pos).2 ((Nat.le_div_iff_mul_le hm).1 base)
      have total := (rounded_iff hk hm (Nat.lt_of_lt_of_le bps_pos hh)).2 price
      refine ⟨forward k p m h, ?_, total⟩
      rw [forward_execution hp hh, ite_eq_left
        ⟨Nat.le_trans base fits.1, Nat.le_trans security (adjustment_fits hr hh), Nat.le_trans total hr⟩]
    next => contradiction

theorem boundary_succeeds {r k m h last : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) (inv : targetBoundary r k m h = some last)
    (positive : 0 < last) :
    ∃ required, requiredRep k last m h = some required ∧ required ≤ r :=
  (healthy_iff hr hk hm hh positive inv).2 (Nat.le_refl last)

theorem successor {r k m h last : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h) (inv : targetBoundary r k m h = some last)
    (hnext : last < wordMax) :
    last + 1 ≤ wordMax ∧
      (requiredRep k (last + 1) m h = none ∨
        ∃ required, requiredRep k (last + 1) m h = some required ∧ r < required) := by
  refine ⟨by omega, ?_⟩
  cases quote : requiredRep k (last + 1) m h with
  | none => exact Or.inl rfl
  | some required =>
    have iffPrice := sufficient_iff hr hk hm hh (Nat.succ_pos last) inv quote
    exact Or.inr ⟨required, rfl, Nat.lt_of_not_ge (fun fit => by have := iffPrice.mp fit; omega)⟩

theorem maximum_no_successor {r k m h : Nat} (hr : r ≤ wordMax) (hk : 0 < k)
    (hm : 0 < m) (hh : bps ≤ h)
    (inv : targetBoundary r k m h = some wordMax) :
    (¬ ∃ p, wordMax < p ∧ p ≤ wordMax) ∧
      ∀ p, 0 < p → p ≤ wordMax →
        ∃ required, requiredRep k p m h = some required ∧ required ≤ r := by
  exact ⟨by omega, fun _ hp hw => (healthy_iff hr hk hm hh hp inv).2 hw⟩

#print axioms wordMax_value
#print axioms zero_commitment_sentinel
#print axioms mulDiv_overflow_guard
#print axioms ceiling_overflow
#print axioms rounded_iff
#print axioms forward_execution
#print axioms inverse_execution
#print axioms inverse_overflow_iff
#print axioms sufficient_iff
#print axioms healthy_iff
#print axioms boundary_succeeds
#print axioms successor
#print axioms maximum_no_successor

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``wordMax_value,
      ``zero_commitment_sentinel,
      ``mulDiv_overflow_guard,
      ``ceiling_overflow,
      ``rounded_iff,
      ``forward_execution,
      ``inverse_execution,
      ``inverse_overflow_iff,
      ``sufficient_iff,
      ``healthy_iff,
      ``boundary_succeeds,
      ``successor,
      ``maximum_no_successor] do
    for dependency in ← collectAxioms theoremName do
      unless allowed.contains dependency do
        throwError "Unexpected axiom {dependency} in {theoremName}"

end Inv01.Current
