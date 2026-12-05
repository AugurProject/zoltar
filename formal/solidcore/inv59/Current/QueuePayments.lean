import ObservedBurn

namespace Inv59Current.QueuePayments
open Inv59.Payout Inv59EntryReads
open ObservedBurn (Legs checked)

def withdraw (obs : Legs) (c : Custody) (caller : Nat) (s : State) : Attempt :=
  withdrawCapitalCash (checked obs.settlement) (checked obs.assignment) c caller s

def acceptsWithdrawal (obs : Legs) (c : Custody) (caller : Nat) (s : State) : Bool :=
  (s.capital caller != 0) &&
  ((s.settlementFees == 0) || (checked obs.settlement (settlementPayment c s)).isSome) &&
  (checked obs.assignment (assignedPayment c caller s)).isSome

def collected (c : Custody) (caller : Nat) (s : State) : State × List Payment :=
  ({s with settlementFees := 0, capital := put s.capital caller 0},
   settlementTrace c s ++ [⟨c.services, caller, s.capital caller⟩])

-- Includes the public zero-assignment rejection and the optional aggregate pull.
theorem classify_withdrawal (obs : Legs) (c : Custody) (caller : Nat) (s : State) :
    withdraw obs c caller s =
      if acceptsWithdrawal obs c caller s then some (collected c caller s) else none := by
  by_cases assigned : s.capital caller = 0 <;> by_cases fees : s.settlementFees = 0 <;>
    cases hf : checked obs.settlement (settlementPayment c s) <;>
    cases ha : checked obs.assignment (assignedPayment c caller s) <;>
    simp_all [withdraw, acceptsWithdrawal, collected, withdrawCapitalCash, withdrawServiceFees,
      settlementPayment, assignedPayment, settlementTrace, record]

-- Committed storage prefix up to the next consumption of the selected word.
-- A reverted call contributes no persistent writes. The other-key constructor
-- also permits successful withdrawals and clear operations on different keys.
inductive BeforeCollection (key : Slot) (initial : Storage) : Storage → Prop where
  | start : BeforeCollection key initial initial
  | credit : BeforeCollection key initial words → (amount : Nat) →
      (fit : (words key).val + amount < 2^256) →
      BeforeCollection key initial (put words key ⟨(words key).val + amount, fit⟩)
  | other : BeforeCollection key initial words → slot ≠ key → (value : Word) →
      BeforeCollection key initial (put words slot value)

theorem pending_amount (steps : BeforeCollection key initial later) :
    (initial key).val ≤ (later key).val := by
  induction steps with
  | start => exact Nat.le_refl _
  | credit prior amount fit ih => simp [put]; omega
  | other prior different value ih => simpa [put, Ne.symm different] using ih

theorem withdrawal_retry {initial laterWords : Storage} (first resumed : Legs)
    (c : Custody) (caller : Nat)
    (rejected : acceptsWithdrawal first c caller (decode c initial) = false)
    (unspent : BeforeCollection (.assigned c.services caller) initial laterWords)
    (eligible : acceptsWithdrawal resumed c caller (decode c laterWords) = true) :
    let s := decode c initial
    let later := decode c laterWords
    committed s (withdraw first c caller s) = (s, []) ∧
    withdraw resumed c caller later = some (collected c caller later) ∧
    s.capital caller ≤ later.capital caller ∧
    (collected c caller later).1.capital caller = 0 ∧
    ∀ neighbor ≠ caller, (collected c caller later).1.capital neighbor = later.capital neighbor := by
  dsimp only
  rw [classify_withdrawal, rejected, classify_withdrawal, eligible]
  refine ⟨rfl, rfl, pending_amount unspent, ?_, ?_⟩
  · simp [collected, put]
  · intro neighbor distinct
    simp [collected, put, distinct]

theorem burn_retry {initial laterWords : Storage} (first resumed : Legs) (c : Custody) (ledger : Nat)
    (entry : AssignmentHistory ((decode c initial).capital ledger) ((decode c initial).localService ledger))
    (next : AssignmentHistory ((decode c laterWords).capital ledger) ((decode c laterWords).localService ledger))
    (positive : (decode c initial).localBurn ledger ≠ 0)
    (rejected : ObservedBurn.allAccepted first c ledger (decode c initial) = false)
    (unspent : BeforeCollection (.localBurn ledger) initial laterWords)
    (eligible : ObservedBurn.allAccepted resumed c ledger (decode c laterWords) = true) :
    let s := decode c initial
    let later := decode c laterWords
    committed s (ObservedBurn.attempt first c ledger s) = (s, []) ∧
    ObservedBurn.attempt resumed c ledger later = some (ObservedBurn.paid c ledger later) ∧
    s.localBurn ledger ≤ later.localBurn ledger ∧
    (ObservedBurn.paid c ledger later).2 =
      ledgerFundingTrace c ledger later ++ [⟨ledger, burnAddress, later.localBurn ledger⟩] ∧
    (ObservedBurn.paid c ledger later).1.localBurn ledger = 0 ∧
    ∀ neighbor ≠ ledger, (ObservedBurn.paid c ledger later).1.capital neighbor =
      later.capital neighbor := by
  intro s later
  change s.localBurn ledger ≠ 0 at positive
  have lower : s.localBurn ledger ≤ later.localBurn ledger := pending_amount unspent
  have remains : later.localBurn ledger ≠ 0 := by omega
  rw [ObservedBurn.classify first c ledger s entry positive,
      ObservedBurn.classify resumed c ledger later next remains, rejected, eligible]
  refine ⟨rfl, rfl, lower, rfl, ?_, fun _ different =>
    Inv59ServiceWrites.ledger_funding_neighbor different⟩
  by_cases zero : later.localService ledger = 0 <;> simp [ObservedBurn.paid, afterFunding, zero, put]

private def custody : Custody := ⟨1, 2⟩
private def selected : Slot := .assigned 2 3
private def initialWords : Storage := fun key =>
  if key = selected then 2 else if key = .assigned 2 4 then 7 else 0
private def laterWords : Storage :=
  put (put (put initialWords selected 5) (.assigned 2 4) 9) (.settlementFees 1) 5

private def receipt (expected : Payment) (fromBefore toBefore : Nat) :
    ObservedBurn.Observation := fun p =>
  if p = expected then
    some ⟨true, true, .decodedTrue, toBefore, toBefore + p.amount,
          fromBefore, fromBefore - p.amount⟩
  else none

private def missing : Legs := ⟨fun _ => none, fun _ => none, fun _ => none⟩
private def resumed : Legs :=
  ⟨receipt ⟨1, 2, 5⟩ 5 9, receipt ⟨2, 3, 5⟩ 14 0, fun _ => none⟩

theorem intervening_credit :
    let s := decode custody initialWords
    let later := decode custody laterWords
    committed s (withdraw missing custody 3 s) = (s, []) ∧
    withdraw resumed custody 3 later = some (collected custody 3 later) ∧
    s.capital 3 = 2 ∧ later.capital 3 = 5 ∧
    (collected custody 3 later).2 = [⟨1, 2, 5⟩, ⟨2, 3, 5⟩] ∧
    (collected custody 3 later).1.capital 4 = 9 := by
  have credits : BeforeCollection selected initialWords laterWords :=
    .other (.other (.credit .start 3 (by decide)) (by decide) 9) (by decide) 5
  obtain ⟨restored, success, _, _, _⟩ := withdrawal_retry missing resumed custody 3
    (by decide) credits (by decide)
  exact ⟨restored, success, rfl, rfl, rfl, rfl⟩

#print axioms classify_withdrawal
#print axioms pending_amount
#print axioms withdrawal_retry
#print axioms burn_retry
#print axioms intervening_credit
end Inv59Current.QueuePayments
