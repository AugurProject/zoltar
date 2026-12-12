import FiniteClaims

namespace Inv13Finite

def wordLimit : Nat := 2 ^ 256

/-- Arithmetic abstraction of the checked Solidity helper after full-precision
    mulDiv has supplied its quotients. The intermediate product may exceed a word. -/
def checkedDelta (amount before after total : Nat) : Option Nat :=
  let old := amount * before / total
  let next := amount * after / total
  if amount < wordLimit ∧ before < wordLimit ∧ after < wordLimit ∧ total < wordLimit ∧
      0 < total ∧ old < wordLimit ∧ next < wordLimit ∧ old ≤ next then
    some (next - old)
  else
    none

theorem checkedDelta_result {amount before after total value : Nat}
    (success : checkedDelta amount before after total = some value) :
    value = delta amount before after total := by
  dsimp only [checkedDelta] at success
  split at success
  · exact (Option.some.inj success).symm
  · contradiction

theorem floor_le_amount (amount position total : Nat) (positive : 0 < total)
    (within : position ≤ total) : amount * position / total ≤ amount := by
  apply (Nat.div_le_iff_le_mul positive).2
  have productLe := Nat.mul_le_mul_left amount within
  omega

theorem checkedDelta_of_fit (amount before after total : Nat)
    (amountFits : amount < wordLimit) (afterFits : after < wordLimit)
    (totalFits : total < wordLimit) (positive : 0 < total)
    (ordered : before ≤ after) (nextFits : amount * after / total < wordLimit) :
    checkedDelta amount before after total = some (delta amount before after total) := by
  have monotone : amount * before / total ≤ amount * after / total := Nat.div_le_div_right (Nat.mul_le_mul_left amount ordered)
  simp [checkedDelta, delta, amountFits, Nat.lt_of_le_of_lt ordered afterFits,
    afterFits, totalFits, positive, Nat.lt_of_le_of_lt monotone nextFits, nextFits, monotone]

/-- Supply caps the inner position. There is no analogous explicit guard
    against the total on the outer position in the coordinator. -/
theorem claim_word_bounds {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n)
    (unitsFit : s.units c.question < wordLimit) (supplyFits : s.supply c.question < wordLimit)
    (neutralFits : s.neutral < wordLimit) (totalFits : s.total < wordLimit)
    (withinSupply : a.recovered c.question + c.shares ≤ s.supply c.question)
    (recoveredUnitsFit : a.recoveredUnits + unitsFor s a.recovered c < wordLimit)
    (cashQuotientFits : cashAt s (a.recoveredUnits + unitsFor s a.recovered c) < wordLimit) :
    let q := c.question
    let x := a.recovered q
    let next := a.recoveredUnits + unitsFor s a.recovered c
    x + c.shares < wordLimit ∧
    checkedDelta (s.units q) x (x + c.shares) (s.supply q) = some (unitsFor s a.recovered c) ∧
    checkedDelta s.neutral a.recoveredUnits next s.total =
      some (delta s.neutral a.recoveredUnits next s.total) := by
  have sharesFit := Nat.lt_of_le_of_lt withinSupply supplyFits
  have unitsQuotientFits := Nat.lt_of_le_of_lt
    (floor_le_amount _ _ _ (s.supplyPositive c.question) withinSupply) unitsFit
  exact ⟨sharesFit,
    checkedDelta_of_fit _ _ _ _ unitsFit sharesFit supplyFits (s.supplyPositive c.question)
      (Nat.le_add_right _ _) unitsQuotientFits,
    checkedDelta_of_fit _ _ _ _ neutralFits recoveredUnitsFit totalFits s.totalPositive
      (Nat.le_add_right _ _) cashQuotientFits⟩

theorem cash_bounds_of_within_total {n : Nat} (s : Snapshot n) (next : Nat)
    (withinTotal : next ≤ s.total) (totalFits : s.total < wordLimit)
    (neutralFits : s.neutral < wordLimit) :
    next < wordLimit ∧ cashAt s next < wordLimit :=
  ⟨Nat.lt_of_le_of_lt withinTotal totalFits,
    Nat.lt_of_le_of_lt (floor_le_amount _ _ _ s.totalPositive withinTotal) neutralFits⟩

/-- A sufficient snapshot budget for the cash leg. The catalogue can omit
    ineligible questions, so a bound suffices in place of exact exhaustion. -/
theorem next_units_within_total {n : Nat} (s : Snapshot n) (a : Ledger n) (c : Claim n)
    (tracked : Tracks s a) (withinSupplies : ∀ i, bump a.recovered c i ≤ s.supply i)
    (budget : sum s.units ≤ s.total) :
    a.recoveredUnits + unitsFor s a.recovered c ≤ s.total := by
  rw [tracked.1, ← cumulative_bump]
  exact Nat.le_trans
    (sum_mono (fun i => floor_le_amount _ _ _ (s.supplyPositive i) (withinSupplies i)))
    budget

#print axioms next_units_within_total
#print axioms claim_word_bounds
#print axioms cash_bounds_of_within_total

end Inv13Finite
