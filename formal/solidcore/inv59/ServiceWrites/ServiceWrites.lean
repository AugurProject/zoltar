import Proof
import BaseProof

namespace Inv59ServiceWrites
open Inv59.Payout

abbrev Balances := Nat → Nat
-- Some supplies the two post-call balance reads after the SafeERC20 checks.
-- None covers a failed read, missing code, revert, or rejected return data.
abbrev Observe := Balances → Payment → Option (Nat × Nat)

def write (observe : Observe) (before : Balances) (p : Payment) : Option Balances := do
  let (senderAfter, recipientAfter) ← observe before p
  if p.sender ≠ p.recipient ∧
      before p.recipient + p.amount = recipientAfter ∧ recipientAfter < 2 ^ 256 ∧
      senderAfter + p.amount = before p.sender ∧ before p.sender < 2 ^ 256 then
    some (put (put before p.sender senderAfter) p.recipient recipientAfter)
  else none

def observedEndpoints (o : Inv59.Observation) : Option (Nat × Nat) :=
  if o.hasCode = true ∧ o.callOK = true ∧
      (o.returnValue = .empty ∨ o.returnValue = .decodedTrue) then
    some (o.senderAfter, o.recipientAfter)
  else none

theorem write_matches_token (distinct : p.sender ≠ p.recipient) (positive : p.amount ≠ 0)
    (sender : o.senderBefore = before p.sender)
    (recipient : o.recipientBefore = before p.recipient) :
    (∃ after, write (fun _ _ => observedEndpoints o) before p = some after) ↔
      Inv59.tokenDelivery (fun _ => o) ⟨p.recipient, p.amount⟩ = some () := by
  by_cases status : o.hasCode = true ∧ o.callOK = true ∧
      (o.returnValue = .empty ∨ o.returnValue = .decodedTrue)
  · obtain ⟨code, call, returndata⟩ := status
    simp [write, observedEndpoints, code, call, returndata, Inv59.tokenDelivery,
      positive, distinct, Inv59.checkedAdd, Inv59.wordLimit, sender, recipient]
    -- Lean 4.36 leaves the checked-add `if` unreduced; case on its bound.
    by_cases bound : o.senderAfter + p.amount <
        115792089237316195423570985008687907853269984665640564039457584007913129639936 <;>
      simp [bound] <;> omega
  · have rejected : ¬ Inv59.accepted o p.amount := fun h => status ⟨h.1, h.2.1, h.2.2.1⟩
    simp [write, observedEndpoints, status, Inv59.tokenDelivery, positive, rejected]

def writes (observe : Observe) (before : Balances) : List Payment → Option Balances
  | [] => some before
  | p :: rest => (write observe before p).bind fun next => writes observe next rest

def incoming (account : Nat) : List Payment → Nat
  | [] => 0
  | p :: rest => (if account = p.recipient then p.amount else 0) + incoming account rest

def outgoing (account : Nat) : List Payment → Nat
  | [] => 0
  | p :: rest => (if account = p.sender then p.amount else 0) + outgoing account rest

theorem write_balance (ok : write observe before p = some after) (account : Nat) :
    after account + outgoing account [p] = before account + incoming account [p] := by
  cases observed : observe before p with
  | none => simp [write, observed] at ok
  | some endpoints =>
    obtain ⟨senderAfter, recipientAfter⟩ := endpoints
    simp [write, observed] at ok
    obtain ⟨⟨distinct, received, _, sent, _⟩, rfl⟩ := ok
    by_cases receiver : account = p.recipient
    · simpa [put, incoming, outgoing, receiver, Ne.symm distinct] using received.symm
    · by_cases sender : account = p.sender
      · subst account
        simpa [put, incoming, outgoing, receiver] using sent
      · simp [put, incoming, outgoing, receiver, sender]

theorem writes_balance (ok : writes observe before trace = some after) (account : Nat) :
    after account + outgoing account trace = before account + incoming account trace := by
  induction trace generalizing before with
  | nil =>
    have same := Option.some.inj ok
    subst after
    simp [incoming, outgoing]
  | cons p rest ih =>
    cases first : write observe before p with
    | none => simp [writes, first] at ok
    | some next =>
      have tail := ih (by simpa [writes, first] using ok : writes observe next rest = some after)
      have head := write_balance first account
      simp only [incoming, outgoing]
      simp only [incoming, outgoing, Nat.add_zero] at head
      omega

inductive Route where
  | assigned (ledger : Nat)
  | owner (ledger owner recipient : Nat)
  | serviceBurn (universeId : Nat)
  | ledgerBurn (ledger : Nat)

def accept : Deliver := fun _ => some ()

-- Obtain the queue updates and ordered positive sends from the existing projection.
def plan (c : Custody) (s : State) : Route → Attempt
  | .assigned ledger => withdrawCapitalCash accept accept c ledger s
  | .owner ledger owner recipient => claimEarnings accept accept accept c ledger owner recipient s
  | .serviceBurn universeId => flushServiceBurn accept accept c universeId s
  | .ledgerBurn ledger => flushLocalBurn accept accept accept c ledger s

theorem assigned_plan (positive : s.capital ledger ≠ 0) :
    plan c s (.assigned ledger) = some (
      {s with settlementFees := 0, capital := put s.capital ledger 0},
      settlementTrace c s ++ [assignedPayment c ledger s]) := by
  by_cases zero : s.settlementFees = 0 <;>
    simp [plan, withdrawCapitalCash, withdrawServiceFees, settlementTrace, settlementPayment,
      assignedPayment, record, accept, positive, zero]

theorem service_burn_plan (positive : s.serviceBurn universeId ≠ 0) :
    plan c s (.serviceBurn universeId) = some (
      {s with settlementFees := 0, serviceBurn := put s.serviceBurn universeId 0},
      settlementTrace c s ++ [⟨c.services, burnAddress, s.serviceBurn universeId⟩]) := by
  by_cases zero : s.settlementFees = 0 <;>
    simp [plan, flushServiceBurn, withdrawServiceFees, settlementTrace, settlementPayment,
      record, accept, positive, zero]

theorem service_burn_empty (empty : s.serviceBurn universeId = 0) :
    plan c s (.serviceBurn universeId) = some ({s with serviceBurn := put s.serviceBurn universeId 0}, []) := by
  simp [plan, flushServiceBurn, empty]

theorem ledger_burn_plan (positive : s.localBurn ledger ≠ 0)
    (assigned : s.localService ledger ≠ 0 → s.capital ledger ≠ 0) :
    plan c s (.ledgerBurn ledger) = some (
      afterFunding ledger {s with localBurn := put s.localBurn ledger 0},
      ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩]) := by
  have funded : FundingAccepted accept accept c ledger
      {s with localBurn := put s.localBurn ledger 0} :=
    ⟨fun _ _ => rfl, fun pull => ⟨assigned pull, rfl⟩⟩
  simp [plan, flushLocalBurn, sendCollateral, positive, funding_succeeds _ _ _ _ _ funded,
    ledgerFundingTrace, settlementTrace, record, accept]

theorem owner_plan (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (materializes : materializedAmount ledger owner s = some amount)
    (positive : amount ≠ 0) (assigned : s.localService ledger ≠ 0 → s.capital ledger ≠ 0) :
    plan c s (.owner ledger owner recipient) = some (
      afterFunding ledger (clearedEntitlement ledger owner s),
      ledgerFundingTrace c ledger s ++ [⟨ledger, recipient, amount⟩]) := by
  have funded : FundingAccepted accept accept c ledger (clearedEntitlement ledger owner s) :=
    ⟨fun _ _ => rfl, fun pull => ⟨assigned pull, rfl⟩⟩
  simp only [plan]
  rw [claim_after_materialization _ _ _ _ _ _ _ _ _ eligible materializes]
  simp only [sendCollateral, positive, ite_false, funding_succeeds _ _ _ _ _ funded]
  simp [record, positive, accept]
  rfl

theorem assignment_neighbor (ok : plan c s (.assigned ledger) = some (after, trace))
    (different : neighbor ≠ ledger) : after.capital neighbor = s.capital neighbor := by
  by_cases zero : s.capital ledger = 0
  · simp [plan, withdrawCapitalCash, zero] at ok
  · rw [assigned_plan zero] at ok
    obtain ⟨rfl, _⟩ := Option.some.inj ok
    simp [put, different]

theorem ledger_funding_neighbor (different : neighbor ≠ ledger) :
    (afterFunding ledger s).capital neighbor = s.capital neighbor := by
  by_cases zero : s.localService ledger = 0 <;> simp [afterFunding, zero, put, different]

structure Committed where
  queues : State
  balances : Balances
  trace : List Payment

def execute (observe : Observe) (c : Custody) (before : Committed) (route : Route) :
    Option Committed := do
  let (queues, trace) ← plan c before.queues route
  let balances ← writes observe before.balances trace
  pure ⟨queues, balances, trace⟩

def commit (before : Committed) (result : Option Committed) : Committed :=
  result.getD {before with trace := []}

theorem delivery_success (planned : plan c before.queues route = some (queues, trace))
    (ok : writes observe before.balances trace = some balances) :
    execute observe c before route = some ⟨queues, balances, trace⟩ ∧
    ∀ account, balances account + outgoing account trace =
      before.balances account + incoming account trace := by
  exact ⟨by simp [execute, planned, ok], writes_balance ok⟩

theorem delivery_reverts (planned : plan c before.queues route = some (queues, trace))
    (failed : writes observe before.balances trace = none) :
    execute observe c before route = none ∧
    commit before (execute observe c before route) = {before with trace := []} := by
  simp [execute, planned, failed, commit]

theorem delivery_retry (planned : plan c before.queues route = some (queues, trace))
    (failed : writes blocked before.balances trace = none)
    (resumed : writes resumedObserve before.balances trace = some balances) :
    let restored := commit before (execute blocked c before route)
    restored = {before with trace := []} ∧
    execute resumedObserve c restored route = some ⟨queues, balances, trace⟩ ∧
    ∀ account, balances account + outgoing account trace =
      before.balances account + incoming account trace := by
  rw [(delivery_reverts planned failed).2]
  exact ⟨rfl, by simp [execute, planned, resumed], writes_balance resumed⟩

theorem writes_append (observe : Observe) (before : Balances) (prefixTrace suffixTrace : List Payment) :
    writes observe before (prefixTrace ++ suffixTrace) =
      (writes observe before prefixTrace).bind fun mid => writes observe mid suffixTrace := by
  induction prefixTrace generalizing before with
  | nil => rfl
  | cons p rest ih =>
    cases first : write observe before p <;> simp [writes, first, ih]

-- The final recipient receives exactly the final send amount relative to
-- the funded snapshot. The full balance equation also includes custody legs.
theorem final_delivery (funded : writes observe before funding = some mid)
    (ok : writes observe before (funding ++ [payment]) = some after) :
    after payment.recipient = mid payment.recipient + payment.amount ∧
    after payment.sender + payment.amount = mid payment.sender := by
  rw [writes_append, funded] at ok
  have last : write observe mid payment = some after := by
    cases result : write observe mid payment
    · simp [writes, result] at ok
    · simpa [writes, result] using ok
  have distinct : payment.sender ≠ payment.recipient := by
    intro same
    cases h : observe mid payment <;> simp [write, same, h] at last
  constructor
  · simpa [outgoing, incoming, Ne.symm distinct] using write_balance last payment.recipient
  · simpa [outgoing, incoming, distinct] using write_balance last payment.sender

theorem failure_after_funding (funded : writes observe before funding = some mid)
    (refused : write observe mid payment = none) :
    writes observe before (funding ++ [payment]) = none := by
  simp [writes_append, funded, writes, refused]

theorem cleared_assignment_no_replay (zero : s.capital ledger = 0) :
    plan c s (.assigned ledger) = none := by
  simp [plan, withdrawCapitalCash, zero]

theorem cleared_ledger_burn_no_replay (zero : s.localBurn ledger = 0) :
    plan c s (.ledgerBurn ledger) = some ({s with localBurn := put s.localBurn ledger 0}, []) := by
  simp [plan, flushLocalBurn, sendCollateral, zero]

#print axioms cleared_assignment_no_replay
#print axioms cleared_ledger_burn_no_replay
#print axioms writes_append

#print axioms Inv59.credit_owned
#print axioms Inv59.local_burn_credit_owned
#print axioms Inv59.service_burn_stays_empty
#print axioms final_delivery
#print axioms failure_after_funding

#print axioms write_matches_token
#print axioms write_balance
#print axioms writes_balance
#print axioms assigned_plan
#print axioms owner_plan
#print axioms service_burn_plan
#print axioms service_burn_empty
#print axioms ledger_burn_plan
#print axioms assignment_neighbor
#print axioms ledger_funding_neighbor
#print axioms delivery_success
#print axioms delivery_reverts
#print axioms delivery_retry

end Inv59ServiceWrites
