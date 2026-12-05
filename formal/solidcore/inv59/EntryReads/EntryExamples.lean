import EntryReads

namespace Inv59EntryReads.Examples
open Inv59.Payout Inv59ServiceWrites Inv59CanonicalDelivery

private def custody : Custody := ⟨1, 2⟩

private def words : Storage
  | .assigned 2 3 => 9
  | .assigned 2 4 => 20
  | .settlementFees 1 => 12
  | .localService 3 => 8
  | .localService 4 => 23
  | .localBurn 3 => 10
  | .localBurn 4 => 19
  | .reportOwner 3 => 9
  | .ownerFees 3 7 => 2
  | .ownerFees 3 9 => 5
  | .ownerFees 4 7 => 13
  | .ownerPosition 3 7 => 8
  | .positionNode 3 8 => 11
  | .leafFees 3 11 => 4
  | .leafFees 3 12 => 14
  | .leafFees 4 11 => 17
  | _ => 0

private def balanceWords (key : Nat) : Word :=
  if key = 1 then 12 else if key = 8 then 1 else if key = 31 then 23 else 0

private def initial : Committed := ⟨decode custody words, fun k => balanceWords k, []⟩

theorem withdrawal_words :
    (executeEntry custody initial (.withdraw 3)).map (fun (r, s) =>
      (r.amount, r.recipient, s.trace.map Payment.amount,
        s.queues.settlementFees, s.queues.capital 3, s.queues.capital 4, s.queues.localService 3,
        s.balances 1, s.balances 2, s.balances 3, s.balances 31)) =
      some (9, 3, [12, 9], 0, 0, 20, 8, 0, 3, 9, 23) := by
  rfl

theorem claim_words :
    (executeClaim custody words initial.balances 3 7 10).map (fun (r, s) =>
      (r.amount, r.recipient, s.trace.map (fun p => (p.sender, p.recipient, p.amount)),
        s.queues.owners (3, 7), s.queues.owners (3, 9), s.queues.owners (4, 7),
        s.queues.leafFees (3, 11), s.queues.leafFees (3, 12), s.queues.leafFees (4, 11),
        s.queues.capital 3, s.queues.capital 4, s.queues.localService 3, s.queues.localService 4,
        s.queues.settlementFees, s.balances 1, s.balances 2, s.balances 3, s.balances 10,
        s.balances 31)) =
      some (6, 10, [(1, 2, 12), (2, 3, 9), (3, 10, 6)], 0, 5, 13, 0, 14, 17,
        0, 20, 0, 23, 0, 0, 3, 3, 6, 23) := by
  rfl

theorem sponsor_self_call :
    let snapshot : Storage := fun slot => match slot with
      | .ownerFees 3 3 => 7
      | .ownerPosition 3 3 => 13
      | .positionNode 3 13 => 15
      | .leafFees 3 15 => 8
      | .ownerPosition 3 9 => 16
      | .positionNode 3 16 => 17
      | .leafFees 3 17 => 2
      | other => words other
    (executeClaim custody snapshot initial.balances 3 3 10).map (fun (r, s) =>
      (r.amount, s.balances 10, s.queues.owners (3, 9), s.queues.leafFees (3, 17),
       s.queues.owners (3, 3), s.queues.leafFees (3, 15))) =
        some (7, 7, 0, 0, 7, 8) := rfl

theorem claim_without_position :
    (executeClaim custody words initial.balances 3 9 10).map (fun (r, s) =>
      (r.amount, r.recipient, s.queues.owners (3, 9), s.queues.leafFees (3, 11), s.balances 10)) =
      some (5, 10, 0, 4, 5) := by
  rfl

theorem empty_services_burn_words :
    (executeEntry custody initial (.flushServices 6)).map (fun (r, s) =>
      (r.amount, r.recipient, s.trace.isEmpty, s.queues.settlementFees, s.balances 1,
        s.balances burnAddress)) =
      some (0, burnAddress, true, 12, 12, 0) := by
  rfl

-- A seeded Services burn demonstrates the positive branch in isolation.
theorem seeded_services_burn_words :
    let seeded : Storage := put (put words (.serviceBurn 2 6) 5) (.serviceBurn 2 7) 7
    let before := {initial with queues := decode custody seeded}
    (executeEntry custody before (.flushServices 6)).map (fun (r, s) =>
      (r.amount, r.recipient, s.trace.map Payment.amount, s.queues.settlementFees,
        s.queues.serviceBurn 6, s.queues.serviceBurn 7, s.queues.capital 3,
        s.balances 1, s.balances 2, s.balances burnAddress)) =
      some (5, burnAddress, [12, 5], 0, 0, 7, 9, 0, 7, 5) := by
  rfl

theorem ledger_burn_words_retry :
    let entry := Entry.flushLedger 3
    let failure := executeEntry custody initial entry
    let restored := commit initial (failure.map Prod.snd)
    let retry := do
      let toppedUp ← transfer restored.balances ⟨8, 3, 1⟩
      executeEntry custody {restored with balances := toppedUp} entry
    (sends initial.balances [⟨1, 2, 12⟩, ⟨2, 3, 9⟩]).map (fun b => b 3) = some 9 ∧
    failure.isNone = true ∧
    (restored.queues.settlementFees, restored.queues.capital 3, restored.queues.localService 3,
      restored.queues.localBurn 3, restored.trace.isEmpty, restored.balances 1, restored.balances 3) =
      (12, 9, 8, 10, true, 12, 0) ∧
    retry.map (fun (r, s) =>
      (r.amount, r.recipient, s.trace.map Payment.amount, s.queues.localBurn 3, s.queues.localBurn 4,
        s.queues.capital 4, s.queues.localService 4, s.balances 1, s.balances 2, s.balances 3,
        s.balances 8, s.balances burnAddress, s.balances 31)) =
      some (10, burnAddress, [12, 9, 10], 0, 19, 20, 23, 0, 3, 0, 0, 10, 23) ∧
    (retry.bind fun (_, s) => executeEntry custody s entry).map (fun (r, s) =>
      (r.amount, s.trace.isEmpty, s.balances burnAddress)) = some (0, true, 10) := by
  exact ⟨rfl, rfl, rfl, rfl, rfl⟩

#print axioms withdrawal_words
#print axioms sponsor_self_call
#print axioms claim_words
#print axioms claim_without_position
#print axioms empty_services_burn_words
#print axioms seeded_services_burn_words
#print axioms ledger_burn_words_retry

end Inv59EntryReads.Examples
