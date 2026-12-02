import Portfolio.Proof
import Maturity.Reachability

namespace Inv67.Reservation

open Inv66 Portfolio

-- An active book plus the cash assigned to zero-holding frozen questions.
-- The removed question retains its supply and units in the frozen entry.
structure State where
  active : Book
  frozen : List (Question × Nat)

def State.WellFormed (s : State) : Prop :=
  s.active.WellFormed ∧ (∀ entry ∈ s.frozen, entry.1.held = 0) ∧
    ((s.active.questions.map Question.id) ++
      (s.frozen.map fun entry => entry.1.id)).Nodup

def State.quote (s : State) : Nat :=
  s.active.aggregateQuote +
    (s.frozen.map fun (q, cash) => Maturity.frozenQuote cash q.units q.claim).sum

-- The zero share burn leaves the checkpoint result intact. The scheduled
-- refresh at the same clock cannot reserve a second time.
def zeroBurn (s : Maturity.State) (t : Maturity.Clock) : Maturity.State :=
  Maturity.checkpoint (Maturity.checkpoint s t) t

theorem zeroBurn_reserves (s : Maturity.State) (t : Maturity.Clock)
    (live : s.frozenCash = none) (mature : Maturity.mature s t = true)
    (positive : s.account.question ≠ 0) :
    zeroBurn s t = Maturity.reserve (Maturity.advance s t) := by
  simp [zeroBurn, Maturity.checkpoint, live, mature, positive, Maturity.reserve,
    Maturity.advance]

def applyCheckpoint (s : State) (left right : List Question) (q : Question)
    (result : Maturity.State) : State :=
  match result.frozenCash with
  | none => s
  | some cash =>
    let a := result.account
    ⟨⟨a.cash, a.escrow, a.carry, a.weight,
      if a.weight = 0 then 1 else s.active.targetNum,
      if a.weight = 0 then 1 else s.active.targetDen, left ++ right⟩,
      (q, cash) :: s.frozen⟩

def releaseValue (b : Book) (q : Question) : Nat :=
  scaledValue q.units b.net b.weight

-- The residual net cash can round up by less than one scaled unit.
-- Fractional release dust can also become accessible carry.
def charge (b : Book) (q : Question) : Nat :=
  if q.units = b.weight then 0 else
    releaseValue b q % scale + (if q.units * b.net % b.weight = 0 then 0 else 1)

inductive Step : State → Nat → Nat → Nat → State → Prop where
  | ordinary (s : State) (z : Book) (d p : Nat) (step : Portfolio.Step s.active d p z) :
      Step s d p 0 { s with active := z }
  | reserveZeroBurn (s : State) (left right : List Question) (q : Question)
      (view : Maturity.State) (t : Maturity.Clock)
      (selected : s.active.questions = left ++ q :: right)
      (valid : s.WellFormed) (zeroHeld : q.held = 0)
      (account : view.account = s.active.account q)
      (clock : t.Valid view) (live : view.frozenCash = none)
      (mature : Maturity.mature view t = true) (positive : q.units ≠ 0) :
      Step s 0 0 (charge s.active q) (applyCheckpoint s left right q (zeroBurn view t))

inductive Run (opening : State) : Nat → Nat → Nat → State → Prop where
  | nil : opening.WellFormed → Run opening 0 0 0 opening
  | snoc {s z : State} {d p r deposit payout cost : Nat} :
      Run opening d p r s → Step s deposit payout cost z → z.WellFormed →
      Run opening (d + deposit) (p + payout) (r + cost) z

private theorem floor_monotone_ratio (x n w m v : Nat) (hw : 0 < w) (hv : 0 < v)
    (price : m * w ≤ n * v) : x * m / v ≤ x * n / w := by
  apply Nat.lt_succ_iff.mp
  apply (Nat.div_lt_iff_lt_mul hv).2
  have bound := (Nat.div_lt_iff_lt_mul hw).1 (Nat.lt_succ_self (x * n / w))
  refine Nat.lt_of_mul_lt_mul_right (?_ : (x * m) * w < (x * n / w + 1) * v * w)
  rw [Nat.mul_assoc x, mulRotate (x * n / w + 1) v w]
  exact Nat.lt_of_le_of_lt (Nat.mul_le_mul_left x price)
    (by simpa only [Nat.mul_assoc] using Nat.mul_lt_mul_of_pos_right bound hv)

private theorem surviving_value_bound (x n w v m r : Nat)
    (hw : 0 < w) (hv : 0 < v) (cap : x ≤ v)
    (price : (m - r) * w ≤ n * v) :
    x * m / v ≤ x * n / w + r := by
  have base := floor_monotone_ratio x n w (m - r) v hw hv price
  have numerator : x * m ≤ x * (m - r) + r * v := by
    calc
      x * m ≤ x * ((m - r) + r) := Nat.mul_le_mul_left _ (by omega)
      _ ≤ _ := by
        rw [Nat.mul_add, Nat.mul_comm r v]
        exact Nat.add_le_add_left (Nat.mul_le_mul_right r cap) _
  exact Nat.le_trans (Nat.div_le_div_right numerator)
    (by rw [Nat.add_mul_div_right _ _ hv]; omega)

private theorem claims_le_units (qs : List Question)
    (valid : ∀ q ∈ qs, q.WellFormed) : claims qs ≤ units qs := by
  induction qs with
  | nil => decide
  | cons q qs ih =>
    exact Nat.add_le_add (floor_le _ _ _ (valid q (by simp)).1)
      (ih (fun x hx => valid x (by simp [hx])))

theorem reserve_bound (s : State) (left right : List Question) (q : Question)
    (view : Maturity.State) (t : Maturity.Clock)
    (selected : s.active.questions = left ++ q :: right)
    (valid : s.active.WellFormed) (zeroHeld : q.held = 0)
    (account : view.account = s.active.account q) :
    (applyCheckpoint s left right q (Maturity.reserve (Maturity.advance view t))).active.potential
      ≤ s.active.potential + charge s.active q := by
  let b := s.active
  let z := (applyCheckpoint s left right q (Maturity.reserve (Maturity.advance view t))).active
  let released := releaseValue b q
  let dust := released % scale
  let rounding := if q.units * b.net % b.weight = 0 then 0 else 1
  have weight : z.weight = b.weight - q.units := by
    simp [z, applyCheckpoint, Maturity.reserve, Maturity.advance, account, Book.account, b]
  have questions : z.questions = left ++ right := by
    simp [z, applyCheckpoint, Maturity.reserve, Maturity.advance]
  have sameClaims : claims z.questions = claims b.questions := by
    simp [questions, show b.questions = left ++ q :: right from selected, claims,
      List.sum_append_nat, Question.claim, zeroHeld]
  have unitCap : units z.questions + q.units ≤ b.weight := by
    have cap := valid.2.2.1
    change units b.questions ≤ b.weight at cap
    simp only [show b.questions = left ++ q :: right from selected, units, List.map_append, List.map_cons, List.sum_append_nat,
      List.sum_cons] at cap
    simp only [questions, units, List.map_append, List.sum_append_nat]
    omega
  have claimCap : claims z.questions ≤ z.weight := by
    apply Nat.le_trans (claims_le_units _ ?_) (show units z.questions ≤ z.weight by omega)
    rw [questions]
    intro x member
    apply valid.2.1
    rw [selected]
    simp only [List.mem_append, List.mem_cons] at member ⊢
    exact member.imp_right Or.inr
  change z.potential ≤ b.potential + charge b q
  by_cases last : q.units = b.weight
  · have zeroWeight : z.weight = 0 := by omega
    have zeroCarry : z.carry = 0 := by
      simp [z, applyCheckpoint, Maturity.reserve, Maturity.advance, account, Book.account, last, b]
    simp [Book.potential, Book.value, zeroWeight, zeroCarry]
  · have partialRelease : q.units < b.weight := by omega
    have backed : b.carry ≤ b.cash * scale := valid.2.2.2.2.1
    obtain ⟨_, _, carrySplit, _, net⟩ :=
      funded_release b.cash b.escrow b.carry q.units b.weight backed partialRelease
    have carryEq : z.carry = (carry b.carry dust).2 := by
      simp [z, applyCheckpoint, Maturity.reserve, Maturity.advance, account, Book.account,
        Account.net, Book.net, dust, released, releaseValue, b, last]
    have netEq : z.net + released = b.net := by
      simpa [z, applyCheckpoint, Maturity.reserve, Maturity.advance, account, Book.account,
        Account.net, Book.net, released, releaseValue, b, last, carry] using net
    change (carry b.carry dust).1 * scale + (carry b.carry dust).2 = b.carry + dust at carrySplit
    have split := Nat.div_add_mod (q.units * b.net) b.weight
    rw [Nat.mul_comm b.weight, ← scaled_eq] at split
    change released * b.weight + q.units * b.net % b.weight = q.units * b.net at split
    have rem := Nat.mod_lt (q.units * b.net) (show 0 < b.weight by omega)
    have price : (z.net - rounding) * b.weight ≤ b.net * z.weight := by
      have total : z.net * b.weight + released * b.weight = b.net * b.weight := by
        rw [← Nat.add_mul, netEq]
      rw [weight, Nat.mul_sub, Nat.sub_mul, Nat.mul_comm b.net q.units]
      by_cases exactRelease : q.units * b.net % b.weight = 0
      · simp [rounding, exactRelease]
        omega
      · simp [rounding, exactRelease]
        omega
    have value := surviving_value_bound (claims z.questions) b.net b.weight
      z.weight z.net rounding (by omega) (by omega) claimCap price
    have valueBound : z.value ≤ b.value + rounding := by
      unfold Book.value
      rw [sameClaims]
      rw [sameClaims] at value
      exact value
    simp only [Book.potential, charge, if_neg last]
    change z.value + z.carry ≤ b.value + b.carry + (dust + rounding)
    omega

private theorem zeroBurn_bound (s : State) (left right : List Question) (q : Question)
    (view : Maturity.State) (t : Maturity.Clock)
    (selected : s.active.questions = left ++ q :: right)
    (valid : s.active.WellFormed) (zeroHeld : q.held = 0)
    (account : view.account = s.active.account q)
    (live : view.frozenCash = none) (mature : Maturity.mature view t = true)
    (positive : q.units ≠ 0) :
    (applyCheckpoint s left right q (zeroBurn view t)).active.potential
      ≤ s.active.potential + charge s.active q := by
  have units : view.account.question ≠ 0 := by simpa [account, Book.account] using positive
  rw [zeroBurn_reserves view t live mature units]
  exact reserve_bound s left right q view t selected valid zeroHeld account

private theorem add_zero_cost (x y d p k : Nat) (h : x + p * k ≤ y + d * k) :
    x + k * p ≤ y + k * d + 0 := by
  rw [Nat.add_zero, Nat.mul_comm k p, Nat.mul_comm k d]
  exact h

private theorem zero_payment (x y r k : Nat) (h : x ≤ y + r) :
    x + k * 0 ≤ y + k * 0 + r := by
  simpa only [Nat.mul_zero, Nat.add_zero] using h

theorem Step.potential_bound {s z : State} {d p r : Nat} (step : Step s d p r z) :
    z.active.potential + scale * p ≤ s.active.potential + scale * d + r := by
  refine Step.rec (motive := fun d p r z _ =>
    z.active.potential + scale * p ≤ s.active.potential + scale * d + r) ?_ ?_ step
  · intro z d p arithmetic
    exact add_zero_cost z.potential s.active.potential d p scale arithmetic.potential_bound
  · intro left right q view t selected valid zeroHeld account clock live mature positive
    apply zero_payment
    exact zeroBurn_bound s left right q view t selected valid.1 zeroHeld account live mature positive

theorem Run.finite_potential {a z : State} {d p r : Nat} (run : Run a d p r z) :
    z.WellFormed ∧ z.active.potential + p * scale ≤ a.active.potential + d * scale + r := by
  induction run with
  | nil valid => exact ⟨valid, by simp⟩
  | snoc _ step valid ih =>
    refine ⟨valid, ?_⟩
    have prior := ih.2
    have next := step.potential_bound
    simp only [Nat.mul_comm scale] at next
    simp only [Nat.add_mul]
    omega

private theorem frozen_quote_zero (entries : List (Question × Nat))
    (empty : ∀ entry ∈ entries, entry.1.held = 0) :
    (entries.map fun (q, cash) => Maturity.frozenQuote cash q.units q.claim).sum = 0 := by
  induction entries with
  | nil => rfl
  | cons entry entries ih =>
    have head := empty entry (by simp)
    have tail := ih (fun x hx => empty x (by simp [hx]))
    obtain ⟨q, cash⟩ := entry
    change q.held = 0 at head
    simp only [List.map_cons, List.sum_cons, tail, Nat.add_zero]
    simp [Question.claim, Maturity.frozenQuote, head]

theorem finite_redemption_bound {a z : State} {d p r : Nat} (run : Run a d p r z) :
    p + z.quote ≤ d + (a.active.potential + r) / scale := by
  obtain ⟨valid, total⟩ := run.finite_potential
  have quoteBound := aggregate_quote_bound z.active valid.1
  have hs : 0 < scale := by decide
  have paid : p + z.quote ≤ (a.active.potential + r + d * scale) / scale := by
    apply (Nat.le_div_iff_mul_le hs).2
    simp only [State.quote, frozen_quote_zero _ valid.2.1, Nat.add_zero, Nat.add_mul]
    omega
  rw [Nat.add_mul_div_right _ _ hs, Nat.add_comm _ d] at paid
  exact paid

private theorem same_raw_budget (n r k : Nat) (positive : 0 < k)
    (room : n % k + r < k) : (n + r) / k = n / k := by
  have small : r < k := by omega
  rw [Nat.add_div positive, Nat.div_eq_of_lt small, Nat.mod_eq_of_lt small,
    if_neg (Nat.not_le_of_lt room), Nat.add_zero]

-- The original whole-unit budget suffices when reservation charges fit
-- in the unused fractional part of that budget.
theorem opening_allowance_of_charge {a z : State} {d p r : Nat} (run : Run a d p r z)
    (room : a.active.potential % scale + r < scale) :
    p + z.quote ≤ d + a.active.openingAllowance := by
  have bound := finite_redemption_bound run
  rw [same_raw_budget _ _ _ (by decide) room] at bound
  exact bound

#print axioms zeroBurn_reserves
#print axioms reserve_bound
#print axioms Step.potential_bound
#print axioms Run.finite_potential
#print axioms finite_redemption_bound
#print axioms opening_allowance_of_charge

end Inv67.Reservation
