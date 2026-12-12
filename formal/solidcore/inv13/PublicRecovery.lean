import WordBounds

namespace Inv13Finite

/-- Projection of a committed coordinator call onto one source basket. -/
structure ObservedClaim {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n)
    (b : Ledger n) (paidNow : Nat) : Prop where
  shares : ∀ i, b.recovered i = bump a.recovered c i
  unitUpdate : ∃ units,
    checkedDelta (s.units c.question) (a.recovered c.question)
      (a.recovered c.question + c.shares) (s.supply c.question) = some units ∧
    b.recoveredUnits = a.recoveredUnits + units
  cashHelper : checkedDelta s.neutral a.recoveredUnits b.recoveredUnits s.total = some paidNow
  paid : b.paid = a.paid + paidNow

theorem observed_step {n : Nat} (s : Snapshot n) (a b : Ledger n) (c : Claim n)
    (paidNow : Nat) (observed : ObservedClaim s a c b paidNow) : b = step s a c := by
  cases b with
  | mk recovered recoveredUnits paid =>
    have hShares := funext observed.shares
    obtain ⟨units, helper, update⟩ := observed.unitUpdate
    have hUnits := update.trans (congrArg (a.recoveredUnits + ·) (checkedDelta_result helper))
    have hPaid := observed.paid.trans (congrArg (a.paid + ·)
      (checkedDelta_result observed.cashHelper))
    simp only at hShares hUnits hPaid
    simp [step, hShares, hUnits, hPaid, unitsFor]

/-- Each constructor consumes the next accepted claim in time order. Rejected
    transactions are outside the projection of committed recovery steps. -/
inductive ObservedRun {n : Nat} (s : Snapshot n) :
    Ledger n → List (Claim n) → Ledger n → Prop where
  | nil (a) : ObservedRun s a [] a
  | cons {a b final c rest paidNow} :
      ObservedClaim s a c b paidNow → ObservedRun s b rest final →
      ObservedRun s a (c :: rest) final

theorem observed_run {n : Nat} (s : Snapshot n) (a final : Ledger n)
    (claims : List (Claim n)) (trace : ObservedRun s a claims final) :
    final = claims.foldl (step s) a := by
  induction trace with
  | nil => rfl
  | cons observed _ ih =>
    rw [List.foldl_cons, ih, observed_step _ _ _ _ _ observed]

theorem observed_catalogue {n : Nat} (s : Snapshot n) (final : Ledger n)
    (claims : List (Claim n)) (trace : ObservedRun s (initial n) claims final) :
    final.recoveredUnits = sum (fun i => s.units i * final.recovered i / s.supply i) ∧
    final.paid = s.neutral * sum (fun i => s.units i * final.recovered i / s.supply i) / s.total := by
  rw [observed_run s _ _ claims trace]
  exact finite_claims s claims

theorem observed_equal_vectors {n : Nat} (s : Snapshot n) (a b : Ledger n)
    (left right : List (Claim n))
    (leftTrace : ObservedRun s (initial n) left a)
    (rightTrace : ObservedRun s (initial n) right b)
    (same : ∀ i, a.recovered i = b.recovered i) :
    a.recoveredUnits = b.recoveredUnits ∧ a.paid = b.paid := by
  rw [observed_run s _ _ left leftTrace, observed_run s _ _ right rightTrace] at same ⊢
  exact equal_final_vectors s left right same

/-- Compare successful public traces by accepted amounts per question.
    The two traces may contain different callers and different claim counts. -/
theorem observed_order_and_split {n : Nat} (s : Snapshot n) (a b : Ledger n)
    (left right : List (Claim n))
    (leftTrace : ObservedRun s (initial n) left a)
    (rightTrace : ObservedRun s (initial n) right b)
    (same : ∀ i, sharesOf i left = sharesOf i right) :
    a.recoveredUnits = b.recoveredUnits ∧ a.paid = b.paid := by
  rw [observed_run s _ _ left leftTrace, observed_run s _ _ right rightTrace]
  exact equal_claim_totals s left right same

#print axioms observed_catalogue
#print axioms observed_order_and_split

end Inv13Finite
