import Combined.Accounting

namespace Inv67.FrozenAllowance

open Inv66 Portfolio Combined

/-- Cash dedicated to a tranche in excess of the actor's current raw quote. -/
def Tranche.unquoted (t : Combined.Tranche) : Nat :=
  t.cash - t.snapshot.quote

def State.frozenQuote (s : Combined.State) : Nat :=
  (s.tranches.map (fun t => t.snapshot.quote)).sum

def State.excluded (s : Combined.State) : Nat :=
  s.active.escrow + (s.tranches.map Tranche.unquoted).sum

theorem Tranche.quote_add_unquoted (t : Combined.Tranche) (valid : t.Valid) :
    t.snapshot.quote + Tranche.unquoted t = t.cash := by
  rw [Tranche.unquoted, Nat.add_sub_of_le]
  have wf := valid.2
  rw [Maturity.State.WellFormed, valid.1] at wf
  have cap := floor_le t.snapshot.account.question t.snapshot.account.supply
    t.snapshot.account.held wf.1
  rw [Frozen.quote_source _ _ valid.1 valid.2,
    redeemed_eq _ _ _ wf.2.1, Frozen.withdraw_source _ _ _ cap]
  let claim := t.snapshot.account.claim
  change Maturity.frozenQuote t.cash t.snapshot.account.question claim ≤ t.cash
  by_cases zero : claim = 0
  · simp [Maturity.frozenQuote, zero]
  by_cases full : claim = t.snapshot.account.question
  · simp only [Maturity.frozenQuote, if_neg zero, if_pos full, Nat.le_refl]
  have scaled := floor_le (t.cash * scale) t.snapshot.account.question claim cap
  simpa [Maturity.frozenQuote, zero, full, scaled_eq,
    Nat.mul_div_cancel _ (show 0 < scale by decide)] using
      (Nat.div_le_div_right (c := scale) scaled)

theorem Tranche.unquoted_le_after_burn (t : Combined.Tranche) (valid : t.Valid)
    (shares : Nat) (owned : shares ≤ t.snapshot.account.held) :
    Tranche.unquoted t ≤ Tranche.unquoted
      {t with snapshot := (Maturity.burn t.snapshot shares).2} := by
  have before := Tranche.quote_add_unquoted t valid
  obtain ⟨wf, _, _, budget⟩ :=
    Frozen.burn_bound t.snapshot t.cash shares valid.1 valid.2 owned
  let next := {t with snapshot := (Maturity.burn t.snapshot shares).2}
  let paid := (Maturity.burn t.snapshot shares).1
  change paid + next.snapshot.quote ≤ t.snapshot.quote at budget
  have nextCash : next.snapshot.frozenCash = some (t.cash - paid) := by
    simp only [next, paid, Maturity.burn, valid.1]
  have nextValid : next.Valid := ⟨by simp [Combined.Tranche.cash, nextCash], wf⟩
  have after := Tranche.quote_add_unquoted next nextValid
  have exactCash : next.cash + paid = t.cash := by
    have cap : paid ≤ t.cash := by omega
    simpa [Combined.Tranche.cash, nextCash] using Nat.sub_add_cancel cap
  change Tranche.unquoted t ≤ Tranche.unquoted next
  omega

theorem reservation_excluded_identity (s : Combined.State) (left right : List Question)
    (q : Question) (id : Nat) (result : Maturity.State) :
    State.excluded (reserve s left right q id result) =
      (reserve s left right q id result).active.escrow +
        Tranche.unquoted ⟨id, q.id, result⟩ + (s.tranches.map Tranche.unquoted).sum := by
  simp [State.excluded, reserve, Nat.add_assoc]

theorem Step.escrow_monotone (step : Combined.Step s d p z) :
    s.active.escrow ≤ z.active.escrow := by
  cases step with
  | ordinary ordinary =>
    simpa [Deposits.frozenCash] using
      (Deposits.step_cash (Reservation.Step.ordinary ⟨s.active, []⟩ _ _ _ ordinary)).2
  | reservation left right q id view clock selected fresh account validClock live mature positive =>
    have unitsNe : view.account.question ≠ 0 := by
      simpa [account, Book.account] using positive
    rw [Reservation.zeroBurn_reserves view clock live mature unitsNe]
    by_cases last : q.units = s.active.weight <;>
      simp [reserve, Reservation.applyCheckpoint, Maturity.reserve, Maturity.advance,
        account, Book.account, last]
  | burn => exact Nat.le_refl _

theorem Step.excluded_monotone (step : Combined.Step s d p z) (valid : s.Valid) :
    State.excluded s ≤ State.excluded z := by
  have escrow := Step.escrow_monotone step
  cases step with
  | ordinary => exact Nat.add_le_add_right escrow _
  | reservation =>
    rw [reservation_excluded_identity]
    unfold State.excluded
    omega
  | burn left right t shares selected positive owned =>
    have tranche := valid.2.2.2 t (by simp [selected])
    have complement := Tranche.unquoted_le_after_burn t tranche shares owned
    simp [State.excluded, selected, List.sum_append_nat]
    omega

theorem Run.accounting (run : Combined.Run a d p z) :
    a.Valid ∧ z.Valid ∧ z.cash + p = a.cash + d ∧ State.excluded a ≤ State.excluded z := by
  induction run with
  | nil valid => exact ⟨valid, valid, by simp⟩
  | snoc _ step active ih =>
    obtain ⟨opening, valid, cash, excluded⟩ := ih
    obtain ⟨nextValid, nextCash, _⟩ := step.accounting valid active
    exact ⟨opening, nextValid, by omega, Nat.le_trans excluded (Step.excluded_monotone step valid)⟩

private theorem frozen_split (ts : List Combined.Tranche) (valid : ∀ t ∈ ts, t.Valid) :
    (ts.map (fun t => t.snapshot.quote)).sum + (ts.map Tranche.unquoted).sum =
      (ts.map Combined.Tranche.cash).sum := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    have head := Tranche.quote_add_unquoted t (valid t (by simp))
    have tail := ih (fun x hx => valid x (by simp [hx]))
    simp only [List.map_cons, List.sum_cons]
    omega

private theorem cash_split (s : Combined.State) (valid : s.Valid) :
    s.cash = s.active.cash + State.frozenQuote s + State.excluded s := by
  have frozen := frozen_split s.tranches valid.2.2.2
  unfold Combined.State.cash State.excluded State.frozenQuote
  omega

/-- Exact cash balance, with the opening active budget and the remaining
    unquoted active cash shown separately. Growth in excluded cash uses budget. -/
theorem Run.allowance_balance (run : Combined.Run a d p z) :
    p + z.quote + (z.active.cash - z.active.aggregateQuote) +
      (State.excluded z - State.excluded a) =
      d + State.frozenQuote a + a.active.cash := by
  obtain ⟨opening, valid, cash, excluded⟩ := Run.accounting run
  have initial := cash_split a opening
  have final := cash_split z valid
  have activeValid : (⟨z.active, []⟩ : Combined.State).Valid := by
    simpa [Combined.State.Valid, Combined.State.questionIds] using
      And.intro valid.1 valid.1.1
  have active := Combined.State.quote_backed ⟨z.active, []⟩ activeValid
  simp [Combined.State.quote, Combined.State.excluded, Combined.State.cash] at active
  have quote : z.quote = z.active.aggregateQuote + State.frozenQuote z := rfl
  omega

theorem Run.opening_allowance (run : Combined.Run a d p z) :
    p + z.quote ≤ d + State.frozenQuote a + a.active.cash := by
  have balance := Run.allowance_balance run
  omega

theorem Run.deposits_of_zero_opening_cash (run : Combined.Run a d p z)
    (emptyCash : a.active.cash = 0) : p + z.quote ≤ d + State.frozenQuote a := by
  simpa [emptyCash] using Run.opening_allowance run

#print axioms Tranche.quote_add_unquoted
#print axioms Tranche.unquoted_le_after_burn
#print axioms reservation_excluded_identity
#print axioms Step.escrow_monotone
#print axioms Step.excluded_monotone
#print axioms Run.accounting
#print axioms Run.allowance_balance
#print axioms Run.opening_allowance
#print axioms Run.deposits_of_zero_opening_cash

end Inv67.FrozenAllowance
