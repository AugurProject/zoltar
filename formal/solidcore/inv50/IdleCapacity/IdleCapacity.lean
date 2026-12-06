import ExactIndex

namespace Inv50.IdleCapacity

open Inv50.Checkpoints Inv50.Current Inv50.ExactIndex OneResolutionFee

/-- Each observation gives the settlement weight actually charged and the
    eligible commitment observed on the capital side. Skipped debits use zero. -/
structure Observation where
  debitWeight : Nat
  eligible : Nat

def weights (history : List Observation) := history.map Observation.debitWeight

def positiveWeights (history : List Observation) :=
  (weights history).filter (· != 0)

private theorem normalize (r : SettlementQuoteReads) (ws : List Nat)
    (carry : r.feeRemainder < scale) :
    applyDebits r ws = applyDebits r (ws.filter (· != 0)) := by
  induction ws generalizing r with
  | nil => rfl
  | cons w rest ih =>
    by_cases zero : w = 0
    · subst w
      simpa [applyDebits, zero_debit r carry] using ih r carry
    · have bounded : (debit r w).feeRemainder < scale := (cash_and_carry ..).2
      simpa [applyDebits, zero] using ih (debit r w) bounded

/-- Any number of extra capacity observations at zero debit can occur
    between arbitrary common positive checkpoint debits, at any book index. -/
theorem equal_books (r : SettlementQuoteReads) (a b : List Observation)
    (carry : r.feeRemainder < scale) (same : positiveWeights a = positiveWeights b) :
    applyDebits r (weights a) = applyDebits r (weights b) := by
  rw [normalize r (weights a) carry, normalize r (weights b) carry, ← positiveWeights, ← positiveWeights, same]

/-- Successful budget and healthy-capacity checks return the Services quote. -/
def admit (cash budget active demand fee : Nat) : Option Nat :=
  if fee ≤ budget ∧ cash ≤ active - demand then some fee else none

private theorem fixed_fee {cash budget active demand fee charged : Nat}
    (ok : admit cash budget active demand fee = some charged) : charged = fee := by
  unfold admit at ok
  split at ok
  · exact (Option.some.inj ok).symm
  · contradiction

def quoted (r : SettlementQuoteReads) (cash bps period minimum : Nat) :=
  purchaseFee cash (r.rawPrincipal cash) bps period minimum

theorem equal_charges (r : SettlementQuoteReads) (a b : List Observation)
    (carry : r.feeRemainder < scale) (same : positiveWeights a = positiveWeights b)
    (cash bps period minimum rate duration : Nat)
    (budget₁ active₁ demand₁ charged₁ budget₂ active₂ demand₂ charged₂ : Nat)
    (left : admit cash budget₁ active₁ demand₁
      (quoted (materializedReads (applyDebits r (weights a)) rate duration) cash bps period minimum) = some charged₁)
    (right : admit cash budget₂ active₂ demand₂
      (quoted (materializedReads (applyDebits r (weights b)) rate duration) cash bps period minimum) = some charged₂) :
    charged₁ = charged₂ := by
  rw [fixed_fee left, fixed_fee right, equal_books r a b carry same]

/-- Each successful charge preserves a cap on the rational conversion
    index, even when the division converting its fee weight is inexact. -/
private theorem index_cap_step (r : SettlementQuoteReads) (w : Nat)
    (backed : r.feeRemainder ≤ r.bookCash * scale)
    (cap : net r ≤ r.bookUnits * scale) (fit : w ≤ r.bookUnits) :
    (debit r w).feeRemainder ≤ (debit r w).bookCash * scale ∧
    net (debit r w) ≤ (debit r w).bookUnits * scale := by
  have earned : scaledFee w (net r) r.bookUnits ≤ net r := by
    unfold scaledFee
    split
    · omega
    · exact Nat.div_le_of_le_mul (Nat.mul_le_mul_right _ fit)
  have conversion := (cash_and_carry w (net r) r.bookUnits r.feeRemainder).1
  constructor
  · change (cashFee _ _ _ _).2 ≤ (r.bookCash - (cashFee _ _ _ _).1) * scale
    rw [Nat.sub_mul]
    unfold net at conversion earned
    omega
  · by_cases empty : r.bookUnits = 0
    · rw [debit_net r w backed fit]
      have : net r = 0 := by simpa [empty] using cap
      simp [this]
    · have positive := Nat.pos_of_ne_zero empty
      let v := r.bookUnits - w
      have hw : w = r.bookUnits - v := by dsimp [v]; omega
      have next := debit_surviving_net r v positive (Nat.sub_le ..) backed
      rw [← hw] at next
      rw [next]
      change rounded (net r * v) r.bookUnits ≤ v * scale
      apply (rounded_le _ _ _ positive).mpr
      calc
        net r * v ≤ r.bookUnits * scale * v := Nat.mul_le_mul_right _ cap
        _ = v * scale * r.bookUnits := by ac_rfl

theorem index_cap_after (r : SettlementQuoteReads) (ws : List Nat)
    (backed : r.feeRemainder ≤ r.bookCash * scale)
    (cap : net r ≤ r.bookUnits * scale) (fit : ws.sum ≤ r.bookUnits) :
    let final := applyDebits r ws
    net final ≤ final.bookUnits * scale ∧ final.outcomeSupply = r.outcomeSupply := by
  induction ws generalizing r with
  | nil => exact ⟨cap, rfl⟩
  | cons w rest ih =>
    simp only [List.sum_cons] at fit
    obtain ⟨backed', cap'⟩ := index_cap_step r w backed cap (by omega)
    exact ih (debit r w) backed' cap' (show rest.sum ≤ r.bookUnits - w by omega)

/-- For a question without outstanding shares the book index cap suffices
    to force the raw principal quote to cash with arbitrary checkpoint partitions. -/
theorem first_question_cash (r : SettlementQuoteReads) (ws : List Nat) (cash : Nat)
    (cashPositive : 0 < cash) (backed : r.feeRemainder ≤ r.bookCash * scale)
    (cap : net r ≤ r.bookUnits * scale) (fit : ws.sum ≤ r.bookUnits)
    (fresh : r.outcomeSupply = 0) :
    let final := applyDebits r ws
    (final.bookUnits ≠ 0 → 0 < net final) →
    final.rawPrincipal cash = cash := by
  dsimp only
  let final := applyDebits r ws
  obtain ⟨netCap, supply⟩ := index_cap_after r ws backed cap fit
  intro positive
  change final.rawPrincipal cash = cash
  by_cases empty : final.bookUnits = 0
  · simp [SettlementQuoteReads.rawPrincipal, empty]
  · have u := Nat.pos_of_ne_zero empty
    have d : 0 < final.bookUnits * scale := Nat.mul_pos u (by decide)
    have n : 0 < net final := positive empty
    let divisor := final.bookUnits * scale
    let amount := cash * divisor
    have remainder : amount % net final < divisor :=
      Nat.lt_of_lt_of_le (Nat.mod_lt _ n) netCap
    have eq : cash * scale * final.bookUnits = amount := by
      simp only [amount, divisor, Nat.mul_assoc, Nat.mul_comm scale]
    rw [quote_nonempty final cash empty, supply.trans fresh, increment, ite_eq_left rfl, eq]
    change rounded (amount / net final * net final) divisor = cash
    have hi := (rounded_le _ _ _ d).mpr (Nat.div_mul_le_self amount (net final))
    have pred : (cash - 1) * divisor + divisor = amount := by
      rw [← Nat.succ_mul, show (cash - 1).succ = cash by omega]
    have parts := Nat.div_add_mod amount (net final)
    rw [Nat.mul_comm (net final)] at parts
    have lo := (below_ceiling (amount / net final * net final) divisor (cash - 1) d).mpr (by omega)
    change rounded (amount / net final * net final) divisor ≤ cash at hi
    omega

/-- The two histories may have different positive weights, totals, capacities
    and opening quote states. Each fresh-question purchase charges the cash basis. -/
theorem first_question_charge (r : SettlementQuoteReads) (history : List Observation)
    (cash bps period minimum budget active demand charged : Nat)
    (positive : 0 < cash) (backed : r.feeRemainder ≤ r.bookCash * scale)
    (cap : net r ≤ r.bookUnits * scale) (fit : (weights history).sum ≤ r.bookUnits)
    (fresh : r.outcomeSupply = 0)
    (live : let final := applyDebits r (weights history)
      final.bookUnits ≠ 0 → 0 < net final)
    (ok : admit cash budget active demand
      (quoted (applyDebits r (weights history)) cash bps period minimum) = some charged) :
    charged = purchaseFee cash cash bps period minimum := by
  rw [fixed_fee ok, quoted, first_question_cash r _ _ positive backed cap fit fresh live]

end Inv50.IdleCapacity

#print axioms Inv50.IdleCapacity.equal_books
#print axioms Inv50.IdleCapacity.equal_charges
#print axioms Inv50.IdleCapacity.index_cap_after
#print axioms Inv50.IdleCapacity.first_question_cash
#print axioms Inv50.IdleCapacity.first_question_charge
