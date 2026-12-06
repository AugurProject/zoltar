import Source

namespace Inv59
open Source

def allow : Deliver := fun _ => some ()
def deny : Deliver := fun _ => none

theorem credit_owned (s t : Queues) (ledger amount : Nat)
    (ok : creditCapital s ledger amount = some t) :
    t.capital ledger = s.capital ledger + amount ∧
    (∀ neighbor, neighbor ≠ ledger → t.capital neighbor = s.capital neighbor) ∧
    t.serviceBurn = s.serviceBurn ∧ t.localBurn = s.localBurn := by
  unfold creditCapital checkedAdd at ok
  split at ok
  · have h : {s with capital := put s.capital ledger (s.capital ledger + amount)} = t := by
      simpa using ok
    subst t
    simp [put] <;> grind
  · simp at ok

theorem service_burn_stays_empty (s t : Queues) (fund send : Deliver) (services u : Nat)
    (emptyQueue : s.serviceBurn = empty.serviceBurn)
    (ok : flushServiceBurn fund send services u s = some (t, [])) :
    t.serviceBurn = empty.serviceBurn := by
  have zero : s.serviceBurn u = 0 := by simp [emptyQueue, empty]
  simp [flushServiceBurn, zero] at ok
  subst t
  funext k
  simp [put, emptyQueue, empty]

theorem withdrawal_success (s : Queues) (services caller : Nat) (fund send : Deliver)
    (positive : s.capital caller ≠ 0)
    (funded : s.settlement ≠ 0 → fund ⟨services, s.settlement⟩ = some ())
    (delivered : send ⟨caller, s.capital caller⟩ = some ()) :
    withdrawCapitalCash fund send services caller s =
      some ({s with settlement := 0, capital := put s.capital caller 0},
        (if s.settlement = 0 then [] else [⟨services, s.settlement⟩]) ++
        [⟨caller, s.capital caller⟩]) := by
  by_cases zero : s.settlement = 0
  · simp [withdrawCapitalCash, withdrawServiceFees, record, positive, delivered, zero]
  · simp [withdrawCapitalCash, withdrawServiceFees, record, positive, delivered, zero, funded zero]

theorem withdrawal_neighbor (s t : Queues) (receipts : List Payment)
    (services caller neighbor : Nat) (fund send : Deliver) (different : neighbor ≠ caller)
    (ok : withdrawCapitalCash fund send services caller s = some (t, receipts)) :
    t.capital neighbor = s.capital neighbor ∧ t.capital caller = 0 ∧
    t.serviceBurn = s.serviceBurn ∧ t.localBurn = s.localBurn := by
  by_cases zero : s.capital caller = 0
  · simp [withdrawCapitalCash, zero] at ok
  · by_cases settle : s.settlement = 0
    · cases h : send ⟨caller, s.capital caller⟩ <;>
        simp_all [withdrawCapitalCash, withdrawServiceFees, record] <;>
        (rw [← ok.1]; simp [put, different])
    · cases h : send ⟨caller, s.capital caller⟩ <;>
        cases f : fund ⟨services, s.settlement⟩ <;>
        simp_all [withdrawCapitalCash, withdrawServiceFees, record] <;>
        (rw [← ok.1]; simp [put, different])

theorem service_burn_success (s : Queues) (services u : Nat) (fund send : Deliver)
    (positive : s.serviceBurn u ≠ 0)
    (funded : s.settlement ≠ 0 → fund ⟨services, s.settlement⟩ = some ())
    (delivered : send ⟨burnAddress, s.serviceBurn u⟩ = some ()) :
    flushServiceBurn fund send services u s =
      some ({s with settlement := 0, serviceBurn := put s.serviceBurn u 0},
        (if s.settlement = 0 then [] else [⟨services, s.settlement⟩]) ++
        [⟨burnAddress, s.serviceBurn u⟩]) := by
  by_cases zero : s.settlement = 0
  · simp [flushServiceBurn, withdrawServiceFees, record, positive, delivered, zero]
  · simp [flushServiceBurn, withdrawServiceFees, record, positive, delivered, zero, funded zero]

theorem local_burn_success (s : Queues) (services ledger : Nat) (fund assign send : Deliver)
    (positive : s.localBurn ledger ≠ 0)
    (delivered : send ⟨burnAddress, s.localBurn ledger⟩ = some ())
    (funded : s.localService ledger ≠ 0 → s.settlement ≠ 0 → fund ⟨services, s.settlement⟩ = some ())
    (assigned : s.localService ledger ≠ 0 → s.capital ledger ≠ 0 ∧
      assign ⟨ledger, s.capital ledger⟩ = some ()) :
    let cleared := {s with localBurn := put s.localBurn ledger 0}
    flushLocalBurn fund assign send services ledger s =
      if s.localService ledger = 0 then some (cleared, [⟨burnAddress, s.localBurn ledger⟩])
      else some ({cleared with
          settlement := 0
          capital := put s.capital ledger 0
          localService := put s.localService ledger 0},
        (if s.settlement = 0 then [] else [⟨services, s.settlement⟩]) ++
        [⟨ledger, s.capital ledger⟩, ⟨burnAddress, s.localBurn ledger⟩]) := by
  by_cases zero : s.localService ledger = 0
  · simp [flushLocalBurn, sendCollateral, record, positive, delivered, zero]
  · unfold flushLocalBurn
    simp only [sendCollateral, positive, ite_false, zero]
    rw [withdrawal_success {s with
        localBurn := put s.localBurn ledger 0
        localService := put s.localService ledger 0} _ _ _ _ (assigned zero).1 (funded zero) (assigned zero).2]
    simp [record, positive, delivered, List.append_assoc]

theorem withdrawal_abort (s : Queues) (services caller : Nat) (fund : Deliver) :
    withdrawCapitalCash fund deny services caller s = none := by
  by_cases zero : s.capital caller = 0
  · simp [withdrawCapitalCash, zero]
  · by_cases settle : s.settlement = 0
    · simp [withdrawCapitalCash, withdrawServiceFees, record, zero, settle, deny]
    · cases h : fund ⟨services, s.settlement⟩ <;>
        simp [withdrawCapitalCash, withdrawServiceFees, record, zero, settle, deny, h]

theorem service_burn_abort (s : Queues) (services u : Nat) (fund : Deliver)
    (positive : s.serviceBurn u ≠ 0) :
    flushServiceBurn fund deny services u s = none := by
  by_cases settle : s.settlement = 0
  · simp [flushServiceBurn, withdrawServiceFees, record, positive, settle, deny]
  · cases h : fund ⟨services, s.settlement⟩ <;>
      simp [flushServiceBurn, withdrawServiceFees, record, positive, settle, deny, h]

theorem payout_abort (s : Queues) (services ledger recipient amount : Nat) (fund assign : Deliver)
    (positive : amount ≠ 0) :
    sendCollateral fund assign deny services ledger recipient amount s = none := by
  unfold sendCollateral
  simp only [positive, ite_false]
  split
  · simp [record, positive, deny]
  · cases withdrawCapitalCash fund assign services ledger
      {s with localService := put s.localService ledger 0} <;> simp [record, positive, deny]

theorem local_burn_abort (s : Queues) (services ledger : Nat) (fund assign : Deliver)
    (positive : s.localBurn ledger ≠ 0) :
    flushLocalBurn fund assign deny services ledger s = none :=
  payout_abort _ _ _ _ _ _ _ positive

theorem claim_abort (beforeCheckpoint beforePayout : Queues)
    (services ledger recipient amount : Nat) (fund assign : Deliver) (positive : amount ≠ 0) :
    committed beforeCheckpoint
      (claimPayout fund assign deny services ledger recipient amount beforePayout) =
      (beforeCheckpoint, []) := by
  simp [claimPayout, payout_abort _ _ _ _ _ _ _ positive, committed]

theorem failure_then_retry (s t : Queues) (receipts : List Payment)
    (failed succeeds : Queues → Attempt) (reverted : failed s = none)
    (later : succeeds s = some (t, receipts)) :
    committed s (failed s) = (s, []) ∧
    succeeds (committed s (failed s)).1 = some (t, receipts) := by
  simp [committed, reverted, later]

theorem zero_withdrawal (s : Queues) (services caller : Nat) (fund send : Deliver)
    (zero : s.capital caller = 0) :
    withdrawCapitalCash fund send services caller s = none := by
  simp [withdrawCapitalCash, zero]

theorem zero_service_burn (s : Queues) (services u : Nat) (fund send : Deliver)
    (zero : s.serviceBurn u = 0) :
    flushServiceBurn fund send services u s = some ({s with serviceBurn := put s.serviceBurn u 0}, []) := by
  simp [flushServiceBurn, zero]

theorem zero_local_burn (s : Queues) (services ledger : Nat) (fund assign send : Deliver)
    (zero : s.localBurn ledger = 0) :
    flushLocalBurn fund assign send services ledger s =
      some ({s with localBurn := put s.localBurn ledger 0}, []) := by
  simp [flushLocalBurn, sendCollateral, zero]

theorem positive_token_delivery (observe : Payment → Observation) (p : Payment)
    (positive : p.amount ≠ 0) :
    tokenDelivery observe p = some () ↔ accepted (observe p) p.amount := by
  simp [tokenDelivery, positive]

theorem local_burn_credit_owned (s t : Queues) (ledger earnings unassigned : Nat)
    (positive : earnings ≠ 0) (ok : creditLocalBurn s ledger earnings unassigned = some t) :
    t.localBurn ledger = s.localBurn ledger + unassigned ∧
    ∀ neighbor, neighbor ≠ ledger → t.localBurn neighbor = s.localBurn neighbor := by
  simp only [creditLocalBurn, positive, ite_false, checkedAdd] at ok
  split at ok
  · have h : {s with localBurn := put s.localBurn ledger (s.localBurn ledger + unassigned)} = t := by
      simpa using ok
    subst t
    simp [put] <;> grind
  · simp at ok

theorem claim_neighbor (s t : Queues) (receipts : List Payment)
    (services ledger recipient amount neighbor : Nat) (fund assign send : Deliver)
    (different : neighbor ≠ ledger)
    (ok : claimPayout fund assign send services ledger recipient amount s = some (t, receipts)) :
    t.capital neighbor = s.capital neighbor := by
  unfold claimPayout at ok
  split at ok
  · simp at ok
  unfold sendCollateral at ok
  split at ok
  · simp_all
  · next positive =>
    by_cases zero : s.localService ledger = 0
    · cases h : send ⟨recipient, amount⟩ <;> simp_all [record]
    · cases h : withdrawCapitalCash fund assign services ledger
          {s with localService := put s.localService ledger 0} with
      | none => simp [zero, h] at ok
      | some result =>
        obtain ⟨funded, incoming⟩ := result
        have frame := (withdrawal_neighbor _ funded incoming services ledger neighbor fund assign different h).1
        cases delivery : send ⟨recipient, amount⟩ <;> simp [zero, h, record, positive, delivery] at ok
        rw [← ok.1]
        exact frame

theorem retry_local_burn (s : Queues) (services ledger : Nat) (fund assign : Deliver)
    (blocked resumed : Payment → Observation) (positive : s.localBurn ledger ≠ 0)
    (refused : ¬ accepted (blocked ⟨burnAddress, s.localBurn ledger⟩) (s.localBurn ledger))
    (delivered : accepted (resumed ⟨burnAddress, s.localBurn ledger⟩) (s.localBurn ledger))
    (funded : s.localService ledger ≠ 0 → s.settlement ≠ 0 → fund ⟨services, s.settlement⟩ = some ())
    (assigned : s.localService ledger ≠ 0 → s.capital ledger ≠ 0 ∧
      assign ⟨ledger, s.capital ledger⟩ = some ()) :
    let rolledBack := (committed s (flushLocalBurn fund assign (tokenDelivery blocked) services ledger s)).1
    rolledBack.localBurn ledger = s.localBurn ledger ∧
    ∃ after receipts,
      flushLocalBurn fund assign (tokenDelivery resumed) services ledger rolledBack = some (after, receipts) ∧
      after.localBurn ledger = 0 ∧ receipts.getLast? = some ⟨burnAddress, s.localBurn ledger⟩ := by
  have failure : flushLocalBurn fund assign (tokenDelivery blocked) services ledger s = none := by
    unfold flushLocalBurn sendCollateral
    simp only [positive, ite_false]
    by_cases zero : s.localService ledger = 0
    · simp [zero, record, tokenDelivery, positive, refused]
    · cases withdrawCapitalCash fund assign services ledger
          {s with localBurn := put s.localBurn ledger 0, localService := put s.localService ledger 0} <;>
        simp [zero, record, tokenDelivery, positive, refused]
  simp only [failure, committed, Option.getD, true_and]
  rw [local_burn_success s services ledger fund assign (tokenDelivery resumed) positive
    ((positive_token_delivery resumed _ positive).2 delivered) funded assigned]
  split <;> refine ⟨_, _, rfl, ?_, ?_⟩ <;> simp [put]

theorem spent_capital_cannot_replay (s t : Queues) (receipts : List Payment)
    (services caller : Nat) (fund send nextFund nextSend : Deliver)
    (first : withdrawCapitalCash fund send services caller s = some (t, receipts)) :
    withdrawCapitalCash nextFund nextSend services caller t = none := by
  apply zero_withdrawal
  exact (withdrawal_neighbor s t receipts services caller (caller + 1) fund send (by omega) first).2.1

theorem spent_service_burn_cannot_replay (s : Queues) (services u : Nat) (fund send : Deliver)
    (positive : s.serviceBurn u ≠ 0)
    (funded : s.settlement ≠ 0 → fund ⟨services, s.settlement⟩ = some ())
    (delivered : send ⟨burnAddress, s.serviceBurn u⟩ = some ()) :
    let after := (committed s (flushServiceBurn fund send services u s)).1
    flushServiceBurn fund send services u after =
      some ({after with serviceBurn := put after.serviceBurn u 0}, []) := by
  simp only [service_burn_success s services u fund send positive funded delivered, committed, Option.getD]
  apply zero_service_burn
  simp [put]

theorem nested_guard (attempt : Attempt) : guarded true attempt = none := rfl

#print axioms credit_owned
#print axioms service_burn_stays_empty
#print axioms withdrawal_success
#print axioms withdrawal_neighbor
#print axioms service_burn_success
#print axioms local_burn_success
#print axioms withdrawal_abort
#print axioms service_burn_abort
#print axioms local_burn_abort
#print axioms claim_abort
#print axioms failure_then_retry
#print axioms zero_withdrawal
#print axioms zero_service_burn
#print axioms zero_local_burn
#print axioms positive_token_delivery
#print axioms local_burn_credit_owned
#print axioms claim_neighbor
#print axioms retry_local_burn
#print axioms spent_capital_cannot_replay
#print axioms spent_service_burn_cannot_replay
#print axioms nested_guard
end Inv59
