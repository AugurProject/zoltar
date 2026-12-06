import Inv19Source
import Inv62Words

namespace Inv19

open Inv62 (limit)

/-- A successful engine multiplication gives the mathematical gross and fits uint256. -/
theorem gross_on_success {filled lot gross : Nat}
    (filledFits : filled < limit) (lotFits : lot < limit)
    (success : engineGross filled lot = some gross) :
    gross = filled * lot ∧ gross < limit := by
  rw [engineGross, Inv62.mul_checked _ _ filledFits lotFits] at success
  by_cases fit : filled * lot < limit
  · simp [Inv62.mul, fit] at success
    exact ⟨success.symm, success ▸ fit⟩
  · simp [Inv62.mul, fit] at success

theorem split_exact {gross shortfall : Nat} (grossFits : gross < limit)
    (shortfallFits : shortfall < limit) :
    adapterSplit gross shortfall = some (min gross shortfall, gross - shortfall) := by
  by_cases excess : shortfall < gross
  · simp [adapterSplit, excess, Inv62.sub_checked _ _ grossFits shortfallFits,
      Inv62.sub, Nat.le_of_lt excess]
  · have le := Nat.le_of_not_gt excess
    simp [adapterSplit, excess, Nat.min_eq_left le, Nat.sub_eq_zero_of_le le]

structure Movement where
  senderBefore : Nat
  senderAfter : Nat
  recipientBefore : Nat
  recipientAfter : Nat

def Movement.fits (m : Movement) : Prop :=
  m.senderBefore < limit ∧ m.senderAfter < limit ∧
  m.recipientBefore < limit ∧ m.recipientAfter < limit

def Movement.accepted (m : Movement) (amount : Nat) : Prop :=
  exactTransfer m.senderBefore m.senderAfter m.recipientBefore m.recipientAfter amount

def Movement.credit (m : Movement) : Nat := m.recipientAfter - m.recipientBefore
def Movement.debit (m : Movement) : Nat := m.senderBefore - m.senderAfter

theorem exact_deltas {m : Movement} {amount : Nat} (fits : m.fits)
    (amountFits : amount < limit) (accepted : m.accepted amount) :
    m.recipientAfter = m.recipientBefore + amount ∧
    m.senderBefore = m.senderAfter + amount := by
  obtain ⟨_, senderFits, recipientFits, _⟩ := fits
  by_cases zero : amount = 0
  · subst amount
    simp only [Movement.accepted, exactTransfer] at accepted
    obtain ⟨sender, recipient⟩ := accepted
    simpa using And.intro recipient sender.symm
  · have observed := accepted
    simp only [Movement.accepted, exactTransfer, ite_eq_right zero] at observed
    obtain ⟨credit, debit⟩ := observed
    rw [Inv62.add_checked _ _ recipientFits amountFits] at credit
    rw [Inv62.add_checked _ _ senderFits amountFits] at debit
    by_cases recipientRoom : m.recipientBefore + amount < limit
    · simp [Inv62.add, recipientRoom] at credit
      by_cases senderRoom : m.senderAfter + amount < limit
      · simp [Inv62.add, senderRoom] at debit
        omega
      · simp [Inv62.add, senderRoom] at debit
    · simp [Inv62.add, recipientRoom] at credit

/-- Engine to adapter, adapter to fork and adapter to burn, respectively.
    Zero calls are projected as identity movements. All observations are raw
    collateral balances at the respective transfer boundaries. -/
theorem proceeds {filled lot gross shortfall net surplus : Nat}
    {receipt fork burn : Movement}
    (filledFits : filled < limit) (lotFits : lot < limit)
    (shortfallFits : shortfall < limit)
    (engine : engineGross filled lot = some gross)
    (adapter : adapterSplit gross shortfall = some (net, surplus))
    (receiptFits : receipt.fits) (forkFits : fork.fits) (burnFits : burn.fits)
    (received : receipt.accepted gross) (forwarded : fork.accepted net)
    (burned : burn.accepted surplus)
    (afterReceipt : receipt.recipientAfter = burn.senderBefore)
    (afterBurn : burn.senderAfter = fork.senderBefore) :
    receipt.credit = filled * lot ∧ receipt.debit = receipt.credit ∧
    fork.credit = min receipt.credit shortfall ∧
    burn.credit = receipt.credit - shortfall ∧
    fork.credit + burn.credit = receipt.credit ∧
    fork.debit + burn.debit = receipt.credit ∧
    fork.senderAfter = receipt.recipientBefore := by
  obtain ⟨grossEq, grossFits⟩ := gross_on_success filledFits lotFits engine
  rw [split_exact grossFits shortfallFits] at adapter
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Option.some.inj adapter).symm
  obtain ⟨credit, debit⟩ := exact_deltas receiptFits grossFits received
  obtain ⟨forkCredit, forkDebit⟩ :=
    exact_deltas forkFits (Nat.lt_of_le_of_lt (Nat.min_le_left ..) grossFits) forwarded
  obtain ⟨burnCredit, burnDebit⟩ :=
    exact_deltas burnFits (Nat.lt_of_le_of_lt (Nat.sub_le ..) grossFits) burned
  unfold Movement.credit Movement.debit
  omega

theorem empty (lot shortfall : Nat) (lotFits : lot < limit) (shortfallFits : shortfall < limit) :
    engineGross 0 lot = some 0 ∧ adapterSplit 0 shortfall = some (0, 0) := by
  rw [engineGross, Inv62.mul_checked _ _ (by decide) lotFits, split_exact (by decide) shortfallFits]
  simp [Inv62.mul, show 0 < limit by decide]

theorem one_unit {gross : Nat} (positive : 0 < gross) (fits : gross < limit) :
    adapterSplit gross 1 = some (1, gross - 1) := by
  rw [split_exact fits (by decide), Nat.min_eq_right positive]

end Inv19

#print axioms Inv19.proceeds
#print axioms Inv19.empty
#print axioms Inv19.one_unit
