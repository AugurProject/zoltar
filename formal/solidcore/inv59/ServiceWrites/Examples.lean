import ServiceWrites

namespace Inv59ServiceWrites.Examples
open Inv59.Payout

private def cash : State :=
  ⟨fun a => if a = 3 then 9 else if a = 5 then 2 else 0,
    fun _ => 0, fun a => if a = 3 then 4 else 0, fun a => if a = 3 then 9 else 0,
    12, fun key => if key = (3, 7) then 2 else 0,
    fun key => if key = (3, 7) then 8 else 0, fun _ => 11,
    fun key => if key = (3, 11) then 4 else 0⟩

private def custody : Custody := ⟨1, 2⟩
private def initial : Committed := ⟨cash, fun a => if a = 1 then 12 else 0, []⟩

private def exactRead : Observe := fun b p =>
  if p.amount ≤ b p.sender then some (b p.sender - p.amount, b p.recipient + p.amount)
  else none

private def pausedBurn : Observe := fun b p =>
  if p.recipient = burnAddress then none else exactRead b p

private def balanceAt (result : Option Committed) (a : Nat) : Option Nat :=
  result.map fun s => s.balances a

theorem assignment_example :
    let result := execute exactRead custody initial (.assigned 3)
    balanceAt result 3 = some 9 ∧ balanceAt result 2 = some 3 ∧
    result.map (fun s => (s.queues.capital 3, s.queues.capital 5)) = some (0, 2) := by
  decide

-- The recipient can also have participated in a custody leg. Here Services
-- keeps 3 from funding and receives 6 more as the selected owner recipient.
theorem owner_example :
    let result := execute exactRead custody initial (.owner 3 7 2)
    balanceAt result 2 = some 9 ∧ balanceAt result 3 = some 3 ∧
    result.map (fun s => (s.queues.owners (3, 7), s.queues.leafFees (3, 11))) = some (0, 0) := by
  decide

theorem ledger_burn_retry_example :
    let failed := execute pausedBurn custody initial (.ledgerBurn 3)
    let restored := commit initial failed
    let retry := execute exactRead custody restored (.ledgerBurn 3)
    failed.isNone = true ∧ restored.balances 1 = 12 ∧ restored.balances burnAddress = 0 ∧
    restored.queues.localBurn 3 = 4 ∧ restored.trace = [] ∧
    balanceAt retry burnAddress = some 4 ∧ balanceAt retry 3 = some 5 ∧
    balanceAt retry 1 = some 0 ∧
    (retry.bind fun s => execute exactRead custody s (.ledgerBurn 3)).map
      (fun s => (s.trace, s.balances burnAddress)) = some ([], 4) := by
  decide

theorem service_burn_examples :
    let empty := execute exactRead custody initial (.serviceBurn 6)
    let seeded := {initial with queues := {cash with serviceBurn := put cash.serviceBurn 6 5}}
    let positive := execute exactRead custody seeded (.serviceBurn 6)
    empty.map (fun s => (s.trace, s.balances 1)) = some ([], 12) ∧
    balanceAt positive burnAddress = some 5 ∧ balanceAt positive 2 = some 7 ∧
    positive.map (fun s => s.queues.serviceBurn 6) = some 0 := by
  decide

#print axioms assignment_example
#print axioms owner_example
#print axioms ledger_burn_retry_example
#print axioms service_burn_examples

end Inv59ServiceWrites.Examples
