import Canonical
import ServiceWrites

namespace Inv59CanonicalDelivery
open Inv59.Payout Inv59ServiceWrites
open Inv58 (maxWord updateSlot)

-- The token index is abstracted to one installed WETH instance. The other
-- token maps and the oracle holder table from INV-58 are unused here.
def accounts (before : Balances) : Inv58.Withdrawal.Accounts :=
  ⟨fun _ _ => 0, fun _ => before⟩

def transfer (before : Balances) (p : Payment) : Option Balances :=
  match Inv58.CanonicalWithdrawal.transfer .weth (accounts before) 0 p.sender p.recipient p.amount with
  | .error _ => none
  | .ok after => some (after.balances 0)

def balanceOf (storage : Balances) (account : Nat) : Nat := storage account

-- A completed WETH call has code and returns ABI true. The post-call
-- reads use the returned storage, including when both keys alias.
def observe : Observe := fun before p =>
  (transfer before p).map fun after => (balanceOf after p.sender, balanceOf after p.recipient)

-- Positive Collateral.send, projected after the two initial STATICCALLs.
-- The word bound on the initial sender read is implicit in its ABI type.
def send (before : Balances) (p : Payment) : Option Balances :=
  if p.amount = 0 then some before else do
    let after ← transfer before p
    if before p.recipient + p.amount = balanceOf after p.recipient ∧
        before p.recipient + p.amount < 2 ^ 256 ∧
        balanceOf after p.sender + p.amount = before p.sender ∧ before p.sender < 2 ^ 256 then
      some after
    else none

theorem transfer_eq :
    transfer before p =
      if p.amount ≤ before p.sender then
        let debited := put before p.sender (before p.sender - p.amount)
        if debited p.recipient + p.amount ≤ maxWord then
          some (put debited p.recipient (debited p.recipient + p.amount))
        else none
      else none := by
  by_cases funded : p.amount ≤ before p.sender
  · let credit := put before p.sender (before p.sender - p.amount) p.recipient + p.amount
    have readAfterDebit :
        updateSlot (fun _ => before) 0 p.sender (before p.sender - p.amount) 0 p.recipient + p.amount =
          credit := by simp [updateSlot, put, credit]
    simp only [transfer, Inv58.CanonicalWithdrawal.transfer, accounts, reduceCtorEq, false_and,
      false_or, Nat.not_lt.mpr funded, ite_false, ite_eq_left funded, readAfterDebit]
    change _ = if credit ≤ maxWord then _ else none
    by_cases fits : credit ≤ maxWord
    · simp only [Nat.not_lt.mpr fits, true_and, ite_false, ite_eq_left fits]
      congr 1
      funext account
      simp [updateSlot, put, credit]
    · simp [Nat.lt_of_not_ge fits, fits]
  · simp [transfer, Inv58.CanonicalWithdrawal.transfer, accounts, Nat.lt_of_not_ge funded, funded]

theorem transfer_frame (ok : transfer before p = some after) :
    ∀ account, account ≠ p.sender → account ≠ p.recipient → after account = before account := by
  rw [transfer_eq] at ok
  split at ok
  · dsimp only at ok
    split at ok
    · obtain rfl := Option.some.inj ok
      intro account sender recipient
      simp [put, sender, recipient]
    · contradiction
  · contradiction

theorem send_eq_write (positive : p.amount ≠ 0) : send before p = write observe before p := by
  by_cases funded : p.amount ≤ before p.sender
  · by_cases alias : p.sender = p.recipient
    · have unchanged : before p.recipient - p.amount + p.amount = before p.recipient :=
        Nat.sub_add_cancel (alias ▸ funded)
      rw [send, ite_eq_right positive, write, observe, transfer_eq, ite_eq_left funded]
      have credited : put before p.sender (before p.sender - p.amount) p.recipient + p.amount =
          before p.recipient := by simpa only [alias, put_same] using unchanged
      dsimp only
      rw [credited]
      by_cases fits : before p.recipient ≤ maxWord
      · simp [fits, balanceOf, alias, positive]
      · simp [fits]
    · by_cases fits : before p.recipient + p.amount ≤ maxWord
      · rw [send, ite_eq_right positive, write, observe, transfer_eq, ite_eq_left funded]
        simp [put, alias, Ne.symm alias, fits, balanceOf, Nat.sub_add_cancel funded]
      · rw [send, ite_eq_right positive, write, observe, transfer_eq, ite_eq_left funded]
        simp [put, Ne.symm alias, fits]
  · rw [send, ite_eq_right positive, write, observe, transfer_eq, ite_eq_right funded]
    rfl

theorem accepted_reads (positive : p.amount ≠ 0)
    (distinct : p.sender ≠ p.recipient) (ok : transfer before p = some after) :
    let observation : Inv59.Observation :=
      ⟨true, true, .decodedTrue, balanceOf before p.recipient, balanceOf after p.recipient,
        balanceOf before p.sender, balanceOf after p.sender⟩
    (∃ result, send before p = some result) ↔
      Inv59.tokenDelivery (fun _ => observation) ⟨p.recipient, p.amount⟩ = some () := by
  rw [send_eq_write positive]
  apply Iff.trans _ (write_matches_token distinct positive rfl rfl)
  have actual : observe before p = some (balanceOf after p.sender, balanceOf after p.recipient) := by
    simp [observe, ok]
  simp [write, actual, observedEndpoints]

def sends (before : Balances) : List Payment → Option Balances
  | [] => some before
  | p :: rest => (send before p).bind fun next => sends next rest

theorem sends_eq_writes (positive : ∀ p ∈ trace, p.amount ≠ 0) :
    sends before trace = writes observe before trace := by
  induction trace generalizing before with
  | nil => rfl
  | cons p rest ih =>
    simp only [sends, writes, send_eq_write (positive p (by simp))]
    rw [show (fun b => sends b rest) = (fun b => writes observe b rest) from
      funext fun _ => ih (fun q h => positive q (List.mem_cons_of_mem _ h))]

def executeCanonical (c : Custody) (before : Committed) (route : Route) :
    Option Committed := do
  let (queues, trace) ← plan c before.queues route
  let balances ← sends before.balances trace
  pure ⟨queues, balances, trace⟩

theorem route_correspondence (planned : plan c before.queues route = some (queues, trace))
    (positive : ∀ p ∈ trace, p.amount ≠ 0) :
    executeCanonical c before route = execute observe c before route := by
  simp [executeCanonical, execute, planned, sends_eq_writes positive]

theorem settlement_positive (member : p ∈ settlementTrace c s) : p.amount ≠ 0 := by
  by_cases zero : s.settlementFees = 0 <;> simp [settlementTrace, zero] at member
  subst p
  exact zero

theorem ledger_funding_positive (assigned : s.localService ledger ≠ 0 → s.capital ledger ≠ 0)
    (member : p ∈ ledgerFundingTrace c ledger s) : p.amount ≠ 0 := by
  by_cases zero : s.localService ledger = 0
  · simp [ledgerFundingTrace, zero] at member
  · simp [ledgerFundingTrace, zero] at member
    rcases member with funding | rfl
    · exact settlement_positive funding
    · exact assigned zero

theorem payout_trace_positive {funding : List Payment} {payment : Payment}
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0)
    (positive : payment.amount ≠ 0) : ∀ p ∈ funding ++ [payment], p.amount ≠ 0 := by
  intro p member
  simp only [List.mem_append, List.mem_singleton] at member
  rcases member with earlier | rfl
  · exact fundingPositive p earlier
  · exact positive

theorem canonical_payout (planned : plan c before.queues route = some (queues, funding ++ [payment]))
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0) (positive : payment.amount ≠ 0)
    (funded : sends before.balances funding = some mid)
    (delivered : send mid payment = some after) :
    executeCanonical c before route = some ⟨queues, after, funding ++ [payment]⟩ ∧
    after payment.recipient = mid payment.recipient + payment.amount ∧
    after payment.sender + payment.amount = mid payment.sender := by
  rw [route_correspondence planned (payout_trace_positive fundingPositive positive)]
  have fundingWrites := (sends_eq_writes fundingPositive).symm.trans funded
  have finalWrite := (send_eq_write positive).symm.trans delivered
  have allWrites : writes observe before.balances (funding ++ [payment]) = some after := by
    simp [writes_append, fundingWrites, writes, finalWrite]
  exact ⟨(delivery_success planned allWrites).1, final_delivery fundingWrites allWrites⟩

theorem canonical_failure_after_funding
    (planned : plan c before.queues route = some (queues, funding ++ [payment]))
    (fundingPositive : ∀ p ∈ funding, p.amount ≠ 0) (positive : payment.amount ≠ 0)
    (funded : sends before.balances funding = some mid) (refused : send mid payment = none) :
    executeCanonical c before route = none ∧
    commit before (executeCanonical c before route) = {before with trace := []} := by
  rw [route_correspondence planned (payout_trace_positive fundingPositive positive)]
  exact delivery_reverts planned (failure_after_funding
    ((sends_eq_writes fundingPositive).symm.trans funded) ((send_eq_write positive).symm.trans refused))

theorem rollback_retry (planned : plan c before.queues route = some (queues, trace))
    (positive : ∀ p ∈ trace, p.amount ≠ 0)
    (failed : sends before.balances trace = none)
    (resumed : sends retryBalances trace = some after) :
    let restored := commit before (executeCanonical c before route)
    executeCanonical c before route = none ∧ restored = {before with trace := []} ∧
    executeCanonical c {restored with balances := retryBalances} route = some ⟨queues, after, trace⟩ ∧
    ∀ account, after account + outgoing account trace = retryBalances account + incoming account trace := by
  rw [sends_eq_writes positive] at resumed
  have failure : executeCanonical c before route = none := by
    simp [executeCanonical, planned, failed]
  rw [failure]
  exact ⟨rfl, rfl, by simp [commit, executeCanonical, planned, sends_eq_writes positive, resumed],
    writes_balance resumed⟩

#print axioms transfer_eq
#print axioms transfer_frame
#print axioms send_eq_write
#print axioms accepted_reads
#print axioms sends_eq_writes
#print axioms route_correspondence
#print axioms settlement_positive
#print axioms ledger_funding_positive
#print axioms payout_trace_positive
#print axioms canonical_payout
#print axioms canonical_failure_after_funding
#print axioms rollback_retry
#print axioms assigned_plan
#print axioms owner_plan
#print axioms ledger_burn_plan
#print axioms service_burn_plan
#print axioms service_burn_empty
#print axioms assignment_neighbor
#print axioms ledger_funding_neighbor

end Inv59CanonicalDelivery
