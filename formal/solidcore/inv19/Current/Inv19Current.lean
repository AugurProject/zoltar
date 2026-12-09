import Inv19CurrentSource
import Inv62Words

/-! INV-19 on main `4e35331bcc`. `SecurityPoolRepairAuction.finalize` computes the gross raise
`filledLots * lotAttoEth` in `_clear`, sends any excess over the shortfall to the burn address
and then sends the rest to the fork authority. Both sends leave the auction clone. -/

namespace Inv19Current

open Inv62 (limit)

/-- A successful checked multiplication gives the mathematical gross and fits uint256. -/
theorem gross_on_success {filled lot g : Nat}
    (filledFits : filled < limit) (lotFits : lot < limit)
    (success : gross filled lot = some g) :
    g = filled * lot ∧ g < limit := by
  rw [gross, Inv62.mul_checked _ _ filledFits lotFits] at success
  by_cases fit : filled * lot < limit
  · simp [Inv62.mul, fit] at success
    exact ⟨success.symm, success ▸ fit⟩
  · simp [Inv62.mul, fit] at success

theorem split_exact {g shortfall : Nat} (grossFits : g < limit)
    (shortfallFits : shortfall < limit) :
    split g shortfall = some (min g shortfall, g - shortfall) := by
  by_cases excess : shortfall < g
  · simp [split, excess, Inv62.sub_checked _ _ grossFits shortfallFits,
      Inv62.sub, Nat.le_of_lt excess]
  · have le := Nat.le_of_not_gt excess
    simp [split, excess, Nat.min_eq_left le, Nat.sub_eq_zero_of_le le]

/-- Raw collateral balances observed around one `Collateral.send`. -/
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

/-- `burn` is the send to `Constants.BURN_ADDRESS` and `fork` the send to the fork authority,
    both from the auction clone and in that order. A zero send is the identity movement.
    Gross cash, the delivered amount and the burned amount reconcile exactly. -/
theorem proceeds {filled lot g shortfall net surplus : Nat} {burn fork : Movement}
    (filledFits : filled < limit) (lotFits : lot < limit) (shortfallFits : shortfall < limit)
    (raised : gross filled lot = some g)
    (divided : split g shortfall = some (net, surplus))
    (burnFits : burn.fits) (forkFits : fork.fits)
    (burned : burn.accepted surplus) (forwarded : fork.accepted net)
    (afterBurn : burn.senderAfter = fork.senderBefore) :
    g = filled * lot ∧
    fork.credit = min g shortfall ∧
    burn.credit = g - shortfall ∧
    fork.credit + burn.credit = g ∧
    burn.debit + fork.debit = g ∧
    burn.senderBefore = fork.senderAfter + g := by
  obtain ⟨grossEq, grossFits⟩ := gross_on_success filledFits lotFits raised
  rw [split_exact grossFits shortfallFits] at divided
  obtain ⟨rfl, rfl⟩ := Prod.mk.inj (Option.some.inj divided).symm
  obtain ⟨burnCredit, burnDebit⟩ :=
    exact_deltas burnFits (Nat.lt_of_le_of_lt (Nat.sub_le ..) grossFits) burned
  obtain ⟨forkCredit, forkDebit⟩ :=
    exact_deltas forkFits (Nat.lt_of_le_of_lt (Nat.min_le_left ..) grossFits) forwarded
  unfold Movement.credit Movement.debit
  omega

/-- An unopened, empty or cancelled sale raises nothing and moves nothing. -/
theorem empty (lot shortfall : Nat) (lotFits : lot < limit) (shortfallFits : shortfall < limit) :
    gross 0 lot = some 0 ∧ split 0 shortfall = some (0, 0) := by
  rw [gross, Inv62.mul_checked _ _ (by decide) lotFits, split_exact (by decide) shortfallFits]
  simp [Inv62.mul, show 0 < limit by decide]

theorem one_unit {g : Nat} (positive : 0 < g) (fits : g < limit) :
    split g 1 = some (1, g - 1) := by
  rw [split_exact fits (by decide), Nat.min_eq_right positive]

/-- With a one-unit shortfall and a positive raise, one unit is delivered and the rest is
    burned, and the three amounts still reconcile. -/
theorem one_unit_proceeds {filled lot g : Nat} {burn fork : Movement}
    (filledFits : filled < limit) (lotFits : lot < limit)
    (raised : gross filled lot = some g) (positive : 0 < g)
    (burnFits : burn.fits) (forkFits : fork.fits)
    (burned : burn.accepted (g - 1)) (forwarded : fork.accepted 1)
    (afterBurn : burn.senderAfter = fork.senderBefore) :
    fork.credit = 1 ∧ burn.credit = g - 1 ∧ fork.credit + burn.credit = g ∧
    burn.debit + fork.debit = g := by
  have grossFits := (gross_on_success filledFits lotFits raised).2
  obtain ⟨_, delivered, burnt, sum, debits, _⟩ :=
    proceeds filledFits lotFits (by decide) raised (one_unit positive grossFits)
      burnFits forkFits burned forwarded afterBurn
  exact ⟨by rw [delivered, Nat.min_eq_right positive], burnt, sum, debits⟩

end Inv19Current

#print axioms Inv19Current.proceeds
#print axioms Inv19Current.empty
#print axioms Inv19Current.one_unit
#print axioms Inv19Current.one_unit_proceeds
