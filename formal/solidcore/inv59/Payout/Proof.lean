import Source

namespace Inv59.Payout

def settlementTrace (c : Custody) (s : State) : List Payment :=
  if s.settlementFees = 0 then [] else [⟨c.settlement, c.services, s.settlementFees⟩]

def ledgerFundingTrace (c : Custody) (ledger : Nat) (s : State) : List Payment :=
  if s.localService ledger = 0 then []
  else settlementTrace c s ++ [⟨c.services, ledger, s.capital ledger⟩]

theorem service_burn_exact (c : Custody) (universeId : Nat) (s after : State)
    (fund send : Deliver) (trace : List Payment)
    (nonempty : s.serviceBurn universeId ≠ 0)
    (success : flushServiceBurn fund send c universeId s = some (after, trace)) :
    trace = settlementTrace c s ++ [⟨c.services, burnAddress, s.serviceBurn universeId⟩] := by
  by_cases zero : s.settlementFees = 0 <;>
    cases hFund : fund (settlementPayment c s) <;>
    cases hSend : send ⟨c.services, burnAddress, s.serviceBurn universeId⟩ <;>
    simp_all [flushServiceBurn, withdrawServiceFees, settlementPayment, settlementTrace, record]

theorem local_burn_exact (c : Custody) (ledger : Nat) (s after : State)
    (fund assign send : Deliver) (trace : List Payment)
    (nonempty : s.localBurn ledger ≠ 0)
    (success : flushLocalBurn fund assign send c ledger s = some (after, trace)) :
    trace = ledgerFundingTrace c ledger s ++ [⟨ledger, burnAddress, s.localBurn ledger⟩] := by
  by_cases localZero : s.localService ledger = 0 <;>
    by_cases capZero : s.capital ledger = 0 <;>
    by_cases settleZero : s.settlementFees = 0 <;>
    cases hFund : fund (settlementPayment c s) <;>
    cases hAssign : assign (assignedPayment c ledger s) <;>
    cases hSend : send ⟨ledger, burnAddress, s.localBurn ledger⟩ <;>
    simp_all [flushLocalBurn, sendCollateral, fundLedger, withdrawCapitalCash, withdrawServiceFees,
      settlementPayment, assignedPayment, ledgerFundingTrace, settlementTrace, record]

def afterFunding (ledger : Nat) (s : State) : State :=
  if s.localService ledger = 0 then s else
  {s with
    settlementFees := 0
    capital := put s.capital ledger 0
    localService := put s.localService ledger 0}

structure FundingAccepted (fund assign : Deliver) (c : Custody) (ledger : Nat)
    (s : State) : Prop where
  settlement : s.localService ledger ≠ 0 → s.settlementFees ≠ 0 →
    fund (settlementPayment c s) = some ()
  assignment : s.localService ledger ≠ 0 →
    s.capital ledger ≠ 0 ∧ assign (assignedPayment c ledger s) = some ()

theorem funding_succeeds (fund assign : Deliver) (c : Custody) (ledger : Nat) (s : State)
    (accepted : FundingAccepted fund assign c ledger s) :
    fundLedger fund assign c ledger s = some (afterFunding ledger s, ledgerFundingTrace c ledger s) := by
  by_cases localZero : s.localService ledger = 0
  · simp [fundLedger, afterFunding, ledgerFundingTrace, localZero]
  · obtain ⟨capNonzero, hAssign⟩ := accepted.assignment localZero
    unfold assignedPayment at hAssign
    by_cases settleZero : s.settlementFees = 0
    · simp [fundLedger, afterFunding, ledgerFundingTrace, settlementTrace, withdrawCapitalCash,
        withdrawServiceFees, record, localZero, capNonzero, settleZero, assignedPayment,
        settlementPayment, hAssign]
    · have hFund := accepted.settlement localZero settleZero
      unfold settlementPayment at hFund
      simp [fundLedger, afterFunding, ledgerFundingTrace, settlementTrace, withdrawCapitalCash,
        withdrawServiceFees, record, localZero, capNonzero, settleZero, assignedPayment,
        settlementPayment, hFund, hAssign]

def clearedEntitlement (ledger owner : Nat) (s : State) : State :=
  let position := s.positionOf (ledger, owner)
  {clearOwner ledger owner s with
    leafFees := if position = 0 then s.leafFees
      else put s.leafFees (selectedLeaf ledger position s) 0}

def materializedAmount (ledger owner : Nat) (s : State) : Option Nat :=
  let key := (ledger, owner)
  let position := s.positionOf key
  if position = 0 then some (s.owners key)
  else checkedAdd (s.owners key) (s.leafFees (selectedLeaf ledger position s))

@[simp] theorem put_same [DecidableEq α] (slots : α → β) (key : α) (value : β) :
    put slots key value key = value := by
  simp [put]

@[simp] theorem put_shadow [DecidableEq α] (slots : α → β) (key : α) (first last : β) :
    put (put slots key first) key last = put slots key last := by
  funext i
  by_cases same : i = key <;> simp [put, same]

theorem claim_after_materialization (fund assign send : Deliver) (c : Custody)
    (ledger owner recipient amount : Nat) (s : State)
    (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (materializes : materializedAmount ledger owner s = some amount) :
    claimEarnings fund assign send c ledger owner recipient s =
      sendCollateral fund assign send c ledger recipient amount (clearedEntitlement ledger owner s) := by
  by_cases noPosition : s.positionOf (ledger, owner) = 0
  · have stored : s.owners (ledger, owner) = amount := by
      simpa [materializedAmount, noPosition] using materializes
    simp [claimEarnings, settleOwner, eligible, noPosition, clearedEntitlement, clearOwner, stored]
  · have added := materializes
    simp only [materializedAmount, noPosition, ite_false] at added
    simp [claimEarnings, settleOwner, eligible, noPosition, added, claimPositionFees, clearOwner,
      clearedEntitlement]

theorem claim_failure_then_retry (c : Custody) (s : State) (ledger owner recipient amount : Nat)
    (fund assign blocked retryFund retryAssign resumed : Deliver)
    (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (materializes : materializedAmount ledger owner s = some amount)
    (nonempty : amount ≠ 0)
    (funded : FundingAccepted fund assign c ledger s)
    (refused : blocked ⟨ledger, recipient, amount⟩ = none)
    (retryFunded : FundingAccepted retryFund retryAssign c ledger s)
    (delivered : resumed ⟨ledger, recipient, amount⟩ = some ()) :
    let cleared := clearedEntitlement ledger owner s
    let failed := claimEarnings fund assign blocked c ledger owner recipient s
    let restored := (committed s failed).1
    (∃ custodyTrace fundedState,
      fundLedger fund assign c ledger cleared = some (fundedState, custodyTrace) ∧
      custodyTrace = ledgerFundingTrace c ledger s) ∧
    failed = none ∧ committed s failed = (s, []) ∧
    restored.owners (ledger, owner) = s.owners (ledger, owner) ∧
    restored.leafFees = s.leafFees ∧
    claimEarnings retryFund retryAssign resumed c ledger owner recipient restored =
      some (afterFunding ledger cleared, ledgerFundingTrace c ledger s ++ [⟨ledger, recipient, amount⟩]) ∧
    (afterFunding ledger cleared).owners (ledger, owner) = 0 ∧
    (s.positionOf (ledger, owner) ≠ 0 →
      (afterFunding ledger cleared).leafFees
        (selectedLeaf ledger (s.positionOf (ledger, owner)) s) = 0) := by
  dsimp only
  have funded' : FundingAccepted fund assign c ledger (clearedEntitlement ledger owner s) := ⟨funded.settlement, funded.assignment⟩
  have retryFunded' :
      FundingAccepted retryFund retryAssign c ledger (clearedEntitlement ledger owner s) :=
    ⟨retryFunded.settlement, retryFunded.assignment⟩
  have initialFunding := funding_succeeds _ _ _ _ _ funded'
  have laterFunding := funding_succeeds _ _ _ _ _ retryFunded'
  have failed : claimEarnings fund assign blocked c ledger owner recipient s = none := by
    rw [claim_after_materialization _ _ _ _ _ _ _ _ _ eligible materializes]
    simp [sendCollateral, nonempty, initialFunding, record, refused]
  refine ⟨⟨_, _, initialFunding, ?_⟩, failed, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · rfl
  · simp [failed, committed]
  · simp [failed, committed]
  · simp [failed, committed]
  · simp only [failed, committed, Option.getD]
    rw [claim_after_materialization _ _ _ _ _ _ _ _ _ eligible materializes]
    simp only [sendCollateral, nonempty, ite_false, laterFunding]
    simp [record, nonempty, delivered]
    rfl
  · by_cases localZero : s.localService ledger = 0 <;>
      simp [afterFunding, clearedEntitlement, clearOwner, localZero]
  · intro hasPosition
    by_cases localZero : s.localService ledger = 0 <;>
      simp [afterFunding, clearedEntitlement, clearOwner, localZero, hasPosition]

#print axioms service_burn_exact
#print axioms local_burn_exact
#print axioms claim_after_materialization
#print axioms claim_failure_then_retry

end Inv59.Payout
