import Portfolio.Model
import Frozen.Accounting

namespace Inv67.PooledFrozen

open Inv66 Inv07.Current Portfolio

structure Pool where
  tranche : FrozenBook
  questions : List Question

def Pool.WellFormed (p : Pool) : Prop :=
  (p.questions.map Question.id).Nodup ∧
  (∀ q ∈ p.questions, q.WellFormed) ∧
  units p.questions ≤ p.tranche.units ∧
  (p.tranche.units = 0 → p.tranche.cash = 0)

def Pool.budget (p : Pool) : Nat := (withdraw p.tranche (claims p.questions)).1

def Pool.quote (p : Pool) (q : Question) : Nat := (withdraw p.tranche q.claim).1

def Pool.quotes (p : Pool) : Nat := (p.questions.map p.quote).sum

def afterShares (q : Question) (shares : Nat) : Question :=
  ⟨q.id, q.units - redeemed q.units q.supply shares, q.supply - shares, q.held - shares⟩

def burn (p : Pool) (left : List Question) (q : Question) (right : List Question)
    (shares : Nat) : Nat × Pool :=
  let (paid, next) := withdraw p.tranche (redeemed q.units q.supply shares)
  (paid, ⟨next, left ++ afterShares q shares :: right⟩)

-- The share conversion is local, but its raw cash quote uses the shared tranche.
theorem quote_source (p : Pool) (q : Question) (valid : q.WellFormed) :
    p.quote q = (withdraw p.tranche (redeemed q.units q.supply q.held)).1 := by
  rw [redeemed_eq _ _ _ valid.2]
  rfl

theorem burn_source (p : Pool) (left : List Question) (q : Question) (right : List Question)
    (shares : Nat) (fits : redeemed q.units q.supply shares ≤ p.tranche.units) :
    let burned := redeemed q.units q.supply shares
    let paid := Maturity.frozenQuote p.tranche.cash p.tranche.units burned
    burn p left q right shares =
      (paid, ⟨⟨p.tranche.cash - paid, p.tranche.units - burned⟩,
        left ++ ⟨q.id, q.units - burned, q.supply - shares, q.held - shares⟩ :: right⟩) := by
  cases p with
  | mk tranche questions =>
    cases tranche
    simp [burn, afterShares, Frozen.withdraw_source _ _ _ fits]

private theorem raw_floor (f : FrozenBook) (x : Nat) (fits : x ≤ f.units) :
    (withdraw f x).1 = x * f.cash / f.units := by
  by_cases zero : x = 0
  · simp [zero, withdraw]
  have hu : 0 < f.units := by omega
  by_cases full : x = f.units
  · rw [full, frozen_last f hu, Nat.mul_comm, Nat.mul_div_cancel _ hu]
  · have hs : 0 < scale := by decide
    have payout := (frozen_partial f x (by omega)).1
    change (withdraw f x).1 = _ at payout
    rw [payout]
    simp only [FrozenBook.net, netCash, Nat.sub_zero]
    rw [← Nat.mul_assoc, Nat.mul_div_mul_right _ _ hs]

private theorem claims_le_units (qs : List Question) (valid : ∀ q ∈ qs, q.WellFormed) :
    claims qs ≤ units qs := by
  induction qs with
  | nil => decide
  | cons q qs ih =>
    exact Nat.add_le_add (floor_le _ _ _ (valid q (by simp)).1)
      (ih (fun r hr => valid r (by simp [hr])))

theorem budget_source (p : Pool) (valid : p.WellFormed) :
    p.budget = claims p.questions * p.tranche.cash / p.tranche.units ∧
    p.budget ≤ p.tranche.cash := by
  have cap := Nat.le_trans (claims_le_units _ valid.2.1) valid.2.2.1
  have formula : p.budget = _ := raw_floor _ _ cap
  exact ⟨formula, by rw [formula]; exact floor_le _ _ _ cap⟩

private theorem sum_floors (f : FrozenBook) (qs : List Question) (cap : claims qs ≤ f.units) :
    (qs.map fun q => (withdraw f q.claim).1).sum ≤ claims qs * f.cash / f.units := by
  induction qs with
  | nil => simp [claims]
  | cons q qs ih =>
    change q.claim + claims qs ≤ f.units at cap
    change (withdraw f q.claim).1 + _ ≤ (q.claim + claims qs) * f.cash / f.units
    rw [raw_floor _ _ (by omega), Nat.add_mul]
    have tail := ih (by omega)
    apply Nat.le_trans (Nat.add_le_add_left tail _)
    by_cases positive : 0 < f.units
    · rw [Nat.add_div positive]
      exact Nat.le_add_right _ _
    · simp [show f.units = 0 by omega]

theorem quotes_le_budget (p : Pool) (valid : p.WellFormed) : p.quotes ≤ p.budget := by
  rw [budget_source p valid |>.1]
  exact sum_floors _ _ (Nat.le_trans (claims_le_units _ valid.2.1) valid.2.2.1)

-- The Portfolio outside-allocation argument, applied to the selected question.
private theorem question_burn (q : Question) (shares : Nat) (valid : q.WellFormed)
    (owned : shares ≤ q.held) :
    let u := redeemed q.units q.supply shares
    let next := afterShares q shares
    u ≤ q.units ∧ next.WellFormed ∧ next.claim + u ≤ q.claim := by
  obtain ⟨held, empty⟩ := valid
  let u := redeemed q.units q.supply shares
  let next := afterShares q shares
  have cap : u ≤ q.units := by
    rw [show u = _ from redeemed_eq _ _ _ empty]
    exact floor_le _ _ _ (by omega)
  refine ⟨cap, ⟨by change q.held - shares ≤ q.supply - shares; omega, ?_⟩, ?_⟩
  · change q.supply - shares = 0 → q.units - u = 0
    intro exhausted
    have full : shares = q.supply := by omega
    simp [u, full, last_question_burn]
  · change next.claim + u ≤ q.claim
    by_cases partialBurn : shares < q.supply
    · have price := (partial_redemption q.units q.supply shares partialBurn).2.1
      have bound := residual q.units q.supply q.held next.units next.supply next.held
        held (by change q.held - shares ≤ q.supply - shares; omega)
        (by omega) (by change 0 < q.supply - shares; omega)
        (by change q.supply - q.held ≤ q.supply - shares - (q.held - shares); omega) price
      change next.claim + q.units ≤ q.claim + (q.units - u) at bound
      omega
    · have full : shares = q.supply := by omega
      have owns : q.held = q.supply := by omega
      have claim : q.claim = q.units := by
        rw [Question.claim, ← redeemed_eq _ _ _ empty, owns, last_question_burn]
      rw [claim]
      simp [next, afterShares, full, u, last_question_burn, Question.claim, owns]

private theorem tranche_burn (f : FrozenBook) (u x y : Nat)
    (cap : x ≤ f.units) (actor : y + u ≤ x) (empty : f.units = 0 → f.cash = 0) :
    let (paid, next) := withdraw f u
    (next.units = 0 → next.cash = 0) ∧
      paid + (withdraw next y).1 ≤ (withdraw f x).1 := by
  by_cases zero : u = 0
  · rw [zero, frozen_zero]
    refine ⟨empty, ?_⟩
    rw [Nat.zero_add, raw_floor _ _ (by omega), raw_floor _ _ cap]
    exact Nat.div_le_div_right (Nat.mul_le_mul_right _ (by omega))
  by_cases full : u = f.units
  · have positive : 0 < f.units := by omega
    have owns : x = f.units := by omega
    have exhausted : y = 0 := by omega
    simp [full, owns, exhausted, frozen_last f positive, frozen_zero]
  · have strict : u < f.units := by omega
    obtain ⟨_, cash, remaining, backing, _⟩ := frozen_partial f u strict
    let r := withdraw f u
    change r.2.cash = f.cash - r.1 at cash
    change r.2.units = f.units - u at remaining
    change f.net * (f.units - u) ≤ r.2.net * f.units at backing
    have hs : 0 < scale := by decide
    have price : f.cash * r.2.units ≤ r.2.cash * f.units := by
      apply Nat.le_of_mul_le_mul_right (c := scale) _ hs
      simpa only [remaining, FrozenBook.net, netCash, Nat.sub_zero, mulRotate _ scale _]
        using backing
    have localCap : y ≤ r.2.units := by omega
    have bound := residual f.cash f.units x r.2.cash r.2.units y cap localCap
      (by omega) (by omega) (by omega) price
    have paid : r.1 ≤ f.cash := by
      change (withdraw f u).1 ≤ _
      rw [raw_floor _ _ (by omega)]
      exact floor_le _ _ _ (by omega)
    change (r.2.units = 0 → r.2.cash = 0) ∧ r.1 + (withdraw r.2 y).1 ≤ _
    rw [raw_floor _ _ localCap, raw_floor _ _ cap]
    omega

inductive Step : Pool → Nat → Pool → Prop where
  | burn (p : Pool) (left right : List Question) (q : Question) (shares : Nat)
      (selected : p.questions = left ++ q :: right)
      (positive : 0 < shares) (owned : shares ≤ q.held) :
      Step p (burn p left q right shares).1 (burn p left q right shares).2

theorem Step.accounting {p z : Pool} {paid : Nat} (step : Step p paid z)
    (valid : p.WellFormed) :
    z.WellFormed ∧ z.tranche.units - units z.questions = p.tranche.units - units p.questions ∧
    paid + z.budget ≤ p.budget := by
  cases step with
  | burn left right q shares selected positive owned =>
    let u := redeemed q.units q.supply shares
    let next := afterShares q shares
    let r := withdraw p.tranche u
    obtain ⟨localCap, nextValid, actor⟩ :=
      question_burn q shares (valid.2.1 q (by simp [selected])) owned
    have oldUnits := valid.2.2.1
    have oldClaims := Nat.le_trans (claims_le_units _ valid.2.1) oldUnits
    simp [selected, units, List.sum_append_nat] at oldUnits
    have postUnits : r.2.units = p.tranche.units - u := rfl
    have nextUnits : next.units = q.units - u := rfl
    have actor' : claims (left ++ next :: right) + u ≤ claims p.questions := by
      simp [selected, claims, List.sum_append_nat]
      change next.claim + u ≤ q.claim at actor
      omega
    obtain ⟨empty, bound⟩ := tranche_burn p.tranche u (claims p.questions)
      (claims (left ++ next :: right)) oldClaims actor' valid.2.2.2
    change Pool.WellFormed ⟨r.2, left ++ next :: right⟩ ∧ _ ∧ _
    refine ⟨⟨?_, ?_, ?_, empty⟩, ?_, bound⟩
    · simpa [selected, next, afterShares] using valid.1
    · intro a ha
      simp only [List.mem_append, List.mem_cons] at ha
      rcases ha with hl | rfl | hr
      · exact valid.2.1 a (by simp [selected, hl])
      · exact nextValid
      · exact valid.2.1 a (by simp [selected, hr])
    · change units (left ++ next :: right) ≤ r.2.units
      simp [units, List.sum_append_nat, postUnits, nextUnits]
      change u ≤ q.units at localCap
      omega
    · change r.2.units - units (left ++ next :: right) = p.tranche.units - units p.questions
      simp [selected, units, List.sum_append_nat, postUnits, nextUnits]
      change u ≤ q.units at localCap
      omega

inductive Run (opening : Pool) : Pool → Nat → Prop where
  | nil : Run opening opening 0
  | snoc {p z : Pool} {total paid : Nat} :
      Run opening p total → Step p paid z → Run opening z (total + paid)

theorem Run.accounting {opening final : Pool} {total : Nat} (run : Run opening final total)
    (valid : opening.WellFormed) :
    final.WellFormed ∧
    final.tranche.units - units final.questions = opening.tranche.units - units opening.questions ∧
    total + final.budget ≤ opening.budget := by
  induction run with
  | nil => exact ⟨valid, rfl, by simp⟩
  | snoc _ step ih =>
    obtain ⟨next, outside, budget⟩ := step.accounting ih.1
    exact ⟨next, outside.trans ih.2.1, by rw [Nat.add_assoc]; omega⟩

theorem finite_withdrawal_bound {opening final : Pool} {total : Nat}
    (run : Run opening final total) (valid : opening.WellFormed) :
    total + final.quotes ≤ claims opening.questions * opening.tranche.cash / opening.tranche.units := by
  obtain ⟨next, _, bound⟩ := run.accounting valid
  rw [← (budget_source opening valid).1]
  exact Nat.le_trans (Nat.add_le_add_left (quotes_le_budget final next) total) bound

#print axioms quote_source
#print axioms burn_source
#print axioms budget_source
#print axioms quotes_le_budget
#print axioms Step.accounting
#print axioms Run.accounting
#print axioms finite_withdrawal_bound

end Inv67.PooledFrozen
