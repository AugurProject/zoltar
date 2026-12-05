import Delivery

namespace Inv59CanonicalDelivery.Examples
open Inv59.Payout Inv59ServiceWrites

private def cash : State :=
  ⟨fun a => if a = 3 then 9 else if a = 5 then 2 else 0,
    fun _ => 0, fun a => if a = 3 then 10 else 0, fun a => if a = 3 then 9 else 0,
    12, fun key => if key = (3, 7) then 2 else 0,
    fun key => if key = (3, 7) then 8 else 0, fun _ => 11,
    fun key => if key = (3, 11) then 4 else 0⟩

private def custody : Custody := ⟨1, 2⟩

private def initial : Committed :=
  ⟨cash, fun a => if a = 1 then 12 else if a = 8 then 1 else 0, []⟩

theorem assignment :
    (executeCanonical custody initial (.assigned 3)).map
      (fun s => (s.balances 1, s.balances 2, s.balances 3, s.queues.capital 3, s.queues.capital 5)) =
      some (0, 3, 9, 0, 2) := by
  decide

theorem owner_claim :
    (executeCanonical custody initial (.owner 3 7 2)).map
      (fun s => (s.balances 2, s.balances 3, s.queues.owners (3, 7), s.queues.leafFees (3, 11))) =
      some (9, 3, 0, 0) := by
  decide

theorem burn_retry :
    let route := Route.ledgerBurn 3
    let funded := sends initial.balances (ledgerFundingTrace custody 3 cash)
    let failure := executeCanonical custody initial route
    let restored := commit initial failure
    let retry := do
      let toppedUp ← transfer restored.balances ⟨8, 3, 1⟩
      executeCanonical custody {restored with balances := toppedUp} route
    funded.map (fun b => (b 1, b 2, b 3)) = some (0, 3, 9) ∧
    failure.isNone = true ∧
    (restored.balances 1, restored.balances 3, restored.balances 8, restored.balances burnAddress,
      restored.queues.capital 3, restored.queues.localService 3, restored.queues.localBurn 3,
      restored.trace.isEmpty) = (12, 0, 1, 0, 9, 9, 10, true) ∧
    retry.map (fun s => (s.balances 1, s.balances 2, s.balances 3, s.balances 8,
      s.balances burnAddress, s.queues.localBurn 3)) = some (0, 3, 0, 0, 10, 0) ∧
    (retry.bind fun s => executeCanonical custody s route).map
      (fun s => (s.trace.isEmpty, s.balances burnAddress)) = some (true, 10) := by
  exact ⟨rfl, rfl, rfl, rfl, rfl⟩

theorem service_burn :
    let seeded := {initial with queues := {cash with serviceBurn := put cash.serviceBurn 6 5}}
    (executeCanonical custody initial (.serviceBurn 6)).map (fun s => s.trace.isEmpty) = some true ∧
    (executeCanonical custody seeded (.serviceBurn 6)).map
      (fun s => (s.balances burnAddress, s.balances 2, s.queues.serviceBurn 6)) = some (5, 7, 0) := by
  decide

theorem self_transfer_and_overflow :
    let wordLimit := 2 ^ 256
    let full : Balances := fun a => if a = 1 then 2 else wordLimit - 1
    let self : Payment := ⟨1, 1, 1⟩
    (transfer full self).map (fun b => b 1) = some 2 ∧
    (send full self).isNone = true ∧
    (transfer full ⟨1, 2, 1⟩).isNone = true ∧
    (send full ⟨1, 2, 0⟩).map (fun b => b 2) = some (wordLimit - 1) := by
  decide

#print axioms assignment
#print axioms owner_claim
#print axioms burn_retry
#print axioms service_burn
#print axioms self_transfer_and_overflow

end Inv59CanonicalDelivery.Examples
