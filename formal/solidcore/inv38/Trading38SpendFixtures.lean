import Trading38SpendBooks
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
private structure SpendSnapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  allowance : Nat
  lockAllowance : Nat
  deriving DecidableEq
private def snapshot (s : State) : SpendSnapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,s.loadSlot (slot 2 3),s.loadSlot (slot 1 3)⟩
private inductive SpendObservation where
  | returned : Nat → SpendSnapshot → SpendObservation
  | error : String → SpendSnapshot → SpendObservation
  deriving DecidableEq
private def context (caller : Nat) := {pairModel.core.context with sender:=caller,value:=0}
private def observe (tree : Option (SolI CallResult)) : Option SpendObservation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s [.word value]) => some (.returned value (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | _ => none
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) 1
private def funded := seed.storeSlot (slot 2 3) 7
private def executeSpend (s : State) (src dst value : Nat) := observe
  (pairModel.callTargetWithContextTree 5000 (.selector 599290589) (context 3) s [.word src,.word dst,.word value])
private def approvedLockDebit : Option SpendObservation := do
  let some first := pairModel.callTargetWithContextTree 5000 (.selector 157198259) (context 2) seed [.word 3,.word 7] | none
  let .ok (.returned post [.word 1]) := SolI.runWith [] first | none
  executeSpend post 1 2 1
/-- Current public spending preserves the infinite allowance and rolls finite charges back
    when the subsequent transfer reverts. Ordinary approval does not authorize lock debits. -/
theorem spendingBoundaries :
    executeSpend funded 2 1 1=some (.returned 1 ⟨1001,0,1001,6,0⟩) ∧
    executeSpend (seed.storeSlot (slot 2 3) (R-1)) 2 1 1=some (.returned 1 ⟨1001,0,1001,R-1,0⟩) ∧
    executeSpend funded 2 2 1=some (.returned 1 ⟨1000,1,1001,6,0⟩) ∧
    executeSpend seed 2 1 1=some (.error "ERC20 transfer amount exceeds spender allowance" ⟨1000,1,1001,0,0⟩) ∧
    executeSpend funded 2 1 2=some (.error "ERC20 transfer amount exceeds sender balance" ⟨1000,1,1001,7,0⟩) ∧
    executeSpend funded 2 0 1=some (.error "ERC20 transfer receiver must not be the zero address" ⟨1000,1,1001,7,0⟩) ∧
    executeSpend seed 1 2 0=some (.returned 1 ⟨1000,1,1001,0,0⟩) ∧
    approvedLockDebit=some (.error "ERC20 transfer amount exceeds spender allowance" ⟨1000,1,1001,7,0⟩) := by native_decide
end Trading38.Allowance
