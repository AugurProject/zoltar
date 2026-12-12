import Current

namespace Inv59Current.ObservedBurn
open Inv59.Payout

-- Each leg has its own occurrence. Missing observations include failed reads.
abbrev Observation := Payment → Option Inv59.Observation

structure Legs where
  settlement : Observation
  assignment : Observation
  payout : Observation

def checked (observed : Observation) (p : Payment) : Option Unit := do
  let o ← observed p
  if Inv59.accepted o p.amount then some () else none

def attempt (obs : Legs) (c : Custody) (ledger : Nat) (s : State) : Attempt :=
  flushLocalBurn (checked obs.settlement) (checked obs.assignment) (checked obs.payout) c ledger s

def allAccepted (obs : Legs) (c : Custody) (ledger : Nat) (s : State) : Bool :=
  ((s.localService ledger == 0) ||
    (((s.settlementFees == 0) || (checked obs.settlement (settlementPayment c s)).isSome) &&
      (checked obs.assignment (assignedPayment c ledger s)).isSome)) &&
    (checked obs.payout ⟨ledger, burnAddress, s.localBurn ledger⟩).isSome

def paid (c : Custody) (ledger : Nat) (s : State) : State × List Payment :=
  (afterFunding ledger {s with localBurn := put s.localBurn ledger 0},
   ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩])

-- A skipped funding leg is never required to return an observation.
theorem classify (obs : Legs) (c : Custody) (ledger : Nat) (s : State)
    (history : AssignmentHistory (s.capital ledger) (s.localService ledger))
    (pending : s.localBurn ledger ≠ 0) :
    attempt obs c ledger s =
      if allAccepted obs c ledger s then some (paid c ledger s) else none := by
  have eq := assignment_equal history
  by_cases mirror : s.localService ledger = 0 <;>
    by_cases fees : s.settlementFees = 0 <;>
    cases hf : checked obs.settlement (settlementPayment c s) <;>
    cases ha : checked obs.assignment (assignedPayment c ledger s) <;>
    cases hp : checked obs.payout ⟨ledger, burnAddress, s.localBurn ledger⟩ <;>
    simp_all [attempt, flushLocalBurn, sendCollateral, fundLedger, withdrawCapitalCash,
      withdrawServiceFees, afterFunding, ledgerFundingTrace, settlementTrace, record,
      allAccepted, paid, assignedPayment, settlementPayment]

theorem retry (first later : Legs) (c : Custody) (ledger : Nat) (s : State)
    (history : AssignmentHistory (s.capital ledger) (s.localService ledger))
    (pending : s.localBurn ledger ≠ 0) (failed : allAccepted first c ledger s = false)
    (resumed : allAccepted later c ledger s = true) :
    let restored := committed s (attempt first c ledger s)
    restored = (s, []) ∧ attempt later c ledger restored.1 = some (paid c ledger s) ∧
    (paid c ledger s).1.localBurn ledger = 0 ∧
    ∀ neighbor ≠ ledger, (paid c ledger s).1.capital neighbor = s.capital neighbor := by
  simp only [classify first c ledger s history pending, failed, Bool.false_eq_true,
    ite_false, committed, Option.getD_none]
  refine ⟨trivial, ?_, ?_, ?_⟩
  · simp [classify later c ledger s history pending, resumed]
  · by_cases zero : s.localService ledger = 0 <;> simp [paid, afterFunding, zero, put]
  · intro neighbor distinct
    exact Inv59ServiceWrites.ledger_funding_neighbor distinct

private def custody : Custody := ⟨1, 2⟩
private def ledger := 3
private def opening : State :=
  let assignments := fun k => if k = ledger then 9 else if k = 4 then 2 else 0
  ⟨assignments, fun _ => 0, fun k => if k = ledger then 5 else 0,
    assignments, 11, fun _ => 0, fun _ => 0, fun _ => 0, fun _ => 0⟩

-- The receipts share one chronological balance history. Settlement sends 11
-- to Services, Services pays 9 to Capital, and Capital burns 5 of those 9.
private def leg (expected : Payment) (ret : Inv59.TokenReturn)
    (fromBefore toBefore : Nat) : Observation := fun p =>
  if p = expected then
    some ⟨true, true, ret, toBefore, toBefore + p.amount, fromBefore, fromBefore - p.amount⟩
  else none

private def delivered : Legs :=
  ⟨leg ⟨1, 2, 11⟩ .empty 11 0, leg ⟨2, 3, 9⟩ .decodedTrue 11 0,
   leg ⟨3, burnAddress, 5⟩ .empty 9 0⟩

theorem funding_failure_retry :
    let refused := {delivered with assignment := leg ⟨2, 3, 9⟩ .decodedFalse 11 0}
    let restored := committed opening (attempt refused custody ledger opening)
    restored = (opening, []) ∧
    attempt delivered custody ledger restored.1 = some (paid custody ledger opening) ∧
    (paid custody ledger opening).2 = [⟨1, 2, 11⟩, ⟨2, 3, 9⟩, ⟨3, burnAddress, 5⟩] ∧
    (paid custody ledger opening).1.capital 4 = 2 := by
  obtain ⟨restored, success, _, _⟩ := retry
    {delivered with assignment := leg ⟨2, 3, 9⟩ .decodedFalse 11 0} delivered custody ledger opening
    nested_assignment (by decide) (by decide) (by decide)
  exact ⟨restored, success, rfl, rfl⟩

#print axioms classify
#print axioms retry
#print axioms funding_failure_retry
end Inv59Current.ObservedBurn
