import Std

namespace Inv25

structure Inputs where
  binding : Nat
  winning : Nat
  actualThreshold : Nat
  nonDecisionThreshold : Nat

def Inputs.cap (p : Inputs) : Nat := p.binding + p.binding / 2
def Inputs.eligiblePrincipal (p : Inputs) : Nat := min p.winning p.cap
def Inputs.rewardBudget (p : Inputs) : Nat := p.binding * 3 / 5
def Inputs.burnBudget (p : Inputs) : Nat := p.binding * 2 / 5

def Inputs.haircut (p : Inputs) (gross : Nat) : Nat :=
  if p.actualThreshold < p.nonDecisionThreshold then
    gross * p.actualThreshold / p.nonDecisionThreshold
  else gross

-- Projection of the allocated helper, including its non-prefix inputs.
def allocated (p : Inputs) (amount cumulative : Nat) : Nat × Nat :=
  if p.eligiblePrincipal = 0 then (p.haircut amount, 0)
  else
    let eligible := min cumulative p.cap - (cumulative - amount)
    (p.haircut (amount + eligible * p.rewardBudget / p.eligiblePrincipal),
      eligible * p.burnBudget / p.eligiblePrincipal)

def Inputs.gross (p : Inputs) (x : Nat) : Nat :=
  if p.eligiblePrincipal = 0 then x
  else x + min x p.cap * p.rewardBudget / p.eligiblePrincipal

def Inputs.payout (p : Inputs) (x : Nat) : Nat := p.haircut (p.gross x)

def Inputs.burn (p : Inputs) (x : Nat) : Nat :=
  if p.eligiblePrincipal = 0 then 0
  else min x p.cap * p.burnBudget / p.eligiblePrincipal

theorem allocated_prefix (p : Inputs) (x : Nat) :
    allocated p x x = (p.payout x, p.burn x) := by
  by_cases h : p.eligiblePrincipal = 0 <;>
    simp [allocated, Inputs.payout, Inputs.gross, Inputs.burn, h]

def ordinary (p : Inputs) (amount cumulative : Nat) : Nat × Nat :=
  let finish := allocated p cumulative cumulative
  let start := cumulative - amount
  let begin := allocated p start start
  (finish.1 - begin.1, finish.2 - begin.2)

theorem ordinary_interval (p : Inputs) {a b : Nat} (hab : a ≤ b) :
    ordinary p (b - a) b = (p.payout b - p.payout a, p.burn b - p.burn a) := by
  have hs : b - (b - a) = a := by omega
  simp [ordinary, hs, allocated_prefix]

private theorem cap_mono (cap : Nat) {a b : Nat} (h : a ≤ b) :
    min a cap ≤ min b cap :=
  Nat.le_min.mpr ⟨Nat.le_trans (Nat.min_le_left a cap) h, Nat.min_le_right a cap⟩

private theorem allocation_mono (cap budget denom : Nat) {a b : Nat} (h : a ≤ b) :
    min a cap * budget / denom ≤ min b cap * budget / denom :=
  Nat.div_le_div_right (Nat.mul_le_mul_right budget (cap_mono cap h))

theorem gross_mono (p : Inputs) {a b : Nat} (h : a ≤ b) : p.gross a ≤ p.gross b := by
  by_cases hz : p.eligiblePrincipal = 0
  · simpa [Inputs.gross, hz] using h
  · simpa [Inputs.gross, hz] using
      Nat.add_le_add h (allocation_mono p.cap p.rewardBudget p.eligiblePrincipal h)

theorem payout_mono (p : Inputs) {a b : Nat} (h : a ≤ b) :
    p.payout a ≤ p.payout b := by
  have hg := gross_mono p h
  by_cases hh : p.actualThreshold < p.nonDecisionThreshold
  · simpa [Inputs.payout, Inputs.haircut, hh] using
      Nat.div_le_div_right (Nat.mul_le_mul_right p.actualThreshold hg)
  · simpa [Inputs.payout, Inputs.haircut, hh] using hg

theorem burn_mono (p : Inputs) {a b : Nat} (h : a ≤ b) :
    p.burn a ≤ p.burn b := by
  by_cases hz : p.eligiblePrincipal = 0
  · simp [Inputs.burn, hz]
  · simpa [Inputs.burn, hz] using allocation_mono p.cap p.burnBudget p.eligiblePrincipal h

-- Contiguous ordered intervals. Repeated cut coordinates give empty pieces.
def Partition : Nat → Nat → List Nat → Prop
  | start, finish, [] => start = finish
  | start, finish, cut :: rest => start ≤ cut ∧ Partition cut finish rest

def totals (p : Inputs) (start : Nat) : List Nat → Nat × Nat
  | [] => (0, 0)
  | cut :: rest =>
    let piece := ordinary p (cut - start) cut
    let tail := totals p cut rest
    (piece.1 + tail.1, piece.2 + tail.2)

theorem partition_order {a b : Nat} {cuts : List Nat} (h : Partition a b cuts) : a ≤ b := by
  induction cuts generalizing a with
  | nil => exact Nat.le_of_eq h
  | cons cut rest ih => exact Nat.le_trans h.1 (ih h.2)

theorem partition_totals (p : Inputs) {a b : Nat} {cuts : List Nat}
    (h : Partition a b cuts) : totals p a cuts = ordinary p (b - a) b := by
  rw [ordinary_interval p (partition_order h)]
  induction cuts generalizing a with
  | nil =>
    have he : a = b := h
    simp [he, totals]
  | cons cut rest ih =>
    have hac := h.1
    have hcb := partition_order h.2
    have hp₁ := payout_mono p hac
    have hp₂ := payout_mono p hcb
    have hb₁ := burn_mono p hac
    have hb₂ := burn_mono p hcb
    simp only [totals, ordinary_interval p hac, ih h.2, Prod.mk.injEq]
    exact ⟨by omega, by omega⟩

abbrev Uint (x : Nat) : Prop := x < 2 ^ 256

-- Bounds on checked operations in allocated(p, x, x). Tests follow the
-- actual branch conditions, so unused products need no bound.
abbrev PrefixFits (p : Inputs) (x : Nat) : Prop :=
  Uint x ∧ Uint p.cap ∧
  (p.eligiblePrincipal ≠ 0 →
    Uint (p.binding * 3) ∧ Uint (p.binding * 2) ∧
    Uint (min x p.cap * p.rewardBudget) ∧ Uint (min x p.cap * p.burnBudget) ∧
    Uint (p.gross x)) ∧
  (p.actualThreshold < p.nonDecisionThreshold → Uint (p.gross x * p.actualThreshold))

abbrev InputsFit (p : Inputs) : Prop :=
  Uint p.binding ∧ Uint p.winning ∧ Uint p.actualThreshold ∧ Uint p.nonDecisionThreshold

-- Subtractions and positive divisors are proved separately from overflow bounds.
theorem ordinary_checked_guards (p : Inputs) {a b : Nat} (h : a ≤ b) :
    b - a ≤ b ∧ p.payout a ≤ p.payout b ∧ p.burn a ≤ p.burn b ∧
    (p.eligiblePrincipal ≠ 0 → 0 < p.eligiblePrincipal) ∧
    (p.actualThreshold < p.nonDecisionThreshold → 0 < p.nonDecisionThreshold) := by
  exact ⟨Nat.sub_le .., payout_mono p h, burn_mono p h,
    Nat.pos_of_ne_zero, fun ht => Nat.lt_of_le_of_lt (Nat.zero_le _) ht⟩

def checkedOrdinary (p : Inputs) (amount cumulative : Nat) : Option (Nat × Nat) :=
  if _h : InputsFit p ∧ amount ≤ cumulative ∧ PrefixFits p cumulative ∧
      PrefixFits p (cumulative - amount) then
    some (ordinary p amount cumulative)
  else none

def checkedPieces (p : Inputs) (a : Nat) : List Nat → Option (Nat × Nat)
  | [] => some (0, 0)
  | cut :: rest => do
    let piece ← checkedOrdinary p (cut - a) cut
    let tail ← checkedPieces p cut rest
    pure (piece.1 + tail.1, piece.2 + tail.2)

theorem prefix_fits_of_le (p : Inputs) {x y : Nat} (h : x ≤ y) (fit : PrefixFits p y) :
    PrefixFits p x := by
  obtain ⟨hy, cap, budgets, haircut⟩ := fit
  have he := cap_mono p.cap h
  have hg := gross_mono p h
  refine ⟨Nat.lt_of_le_of_lt h hy, cap, ?_, ?_⟩
  · intro hn
    obtain ⟨rewardBase, burnBase, reward, burn, gross⟩ := budgets hn
    exact ⟨rewardBase, burnBase,
      Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ he) reward,
      Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ he) burn,
      Nat.lt_of_le_of_lt hg gross⟩
  · intro ht
    exact Nat.lt_of_le_of_lt (Nat.mul_le_mul_right _ hg) (haircut ht)

theorem checked_interval (p : Inputs) {x y : Nat} (hxy : x ≤ y)
    (inputs : InputsFit p) (finish : PrefixFits p y) :
    checkedOrdinary p (y - x) y = some (ordinary p (y - x) y) := by
  have hs : y - (y - x) = x := by omega
  unfold checkedOrdinary
  have start : PrefixFits p (y - (y - x)) := by
    rw [hs]
    exact prefix_fits_of_le p hxy finish
  rw [dif_pos ⟨inputs, Nat.sub_le .., finish, start⟩]

theorem checked_partition (p : Inputs) {a b : Nat} {cuts : List Nat}
    (h : Partition a b cuts) (inputs : InputsFit p) (finish : PrefixFits p b) :
    checkedPieces p a cuts = some (ordinary p (b - a) b) ∧
    checkedOrdinary p (b - a) b = some (ordinary p (b - a) b) := by
  refine ⟨?_, checked_interval p (partition_order h) inputs finish⟩
  rw [← partition_totals p h]
  induction cuts generalizing a with
  | nil => rfl
  | cons cut rest ih =>
    have hc := prefix_fits_of_le p (partition_order h.2) finish
    simp [checkedPieces, totals, checked_interval p h.1 inputs hc, ih h.2]

theorem successful_partition (p : Inputs) {a b : Nat} {cuts : List Nat}
    {result : Nat × Nat} (h : Partition a b cuts)
    (success : checkedOrdinary p (b - a) b = some result) :
    checkedPieces p a cuts = some result := by
  by_cases fit : InputsFit p ∧ b - a ≤ b ∧ PrefixFits p b ∧ PrefixFits p (b - (b - a))
  · have both := checked_partition p h fit.1 fit.2.2.1
    rw [both.1, ← both.2, success]
  · simp only [checkedOrdinary, dif_neg fit, reduceCtorEq] at success

theorem whole (p : Inputs) (x : Nat) :
    ordinary p x x = (p.payout x, p.burn x) := by
  have zero : allocated p 0 0 = (0, 0) := by
    by_cases h : p.actualThreshold < p.nonDecisionThreshold <;>
      simp [allocated, Inputs.haircut, h]
  simp [ordinary, allocated_prefix p x, zero]

theorem split (p : Inputs) {a cut b : Nat} (left : a ≤ cut) (right : cut ≤ b) :
    (ordinary p (cut - a) cut).1 + (ordinary p (b - cut) b).1 =
      (ordinary p (b - a) b).1 ∧
    (ordinary p (cut - a) cut).2 + (ordinary p (b - cut) b).2 =
      (ordinary p (b - a) b).2 := by
  have h : Partition a b [cut, b] := ⟨left, right, rfl⟩
  have totalsEq := partition_totals p h
  exact ⟨by simpa [totals] using congrArg Prod.fst totalsEq,
    by simpa [totals] using congrArg Prod.snd totalsEq⟩

-- Cap 7, eligible principal 7, reward budget 3, burn budget 2.
-- The burn jumps at 7 and flattens; the 4/7 payout keeps rounding above 7.
example : (ordinary ⟨5, 19, 4, 7⟩ 1 7, ordinary ⟨5, 19, 4, 7⟩ 1 9) =
    ((1, 1), (0, 0)) := by decide
example : totals ⟨5, 19, 4, 7⟩ 0 [6, 7, 8, 19] = (12, 2) := by decide
example : ordinary ⟨5, 19, 4, 7⟩ 19 19 = (12, 2) := by decide
example : ordinary ⟨0, 19, 4, 7⟩ 19 19 = (10, 0) := by decide

#print axioms allocated_prefix
#print axioms ordinary_checked_guards
#print axioms partition_totals
#print axioms checked_partition
#print axioms successful_partition
#print axioms whole
#print axioms split

end Inv25
