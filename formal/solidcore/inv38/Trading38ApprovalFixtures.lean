import Trading38PublicApprove
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
private structure Snapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  allowance : Nat
  lockAllowance : Nat
  deriving DecidableEq
private def snapshot (s : State) : Snapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,s.loadSlot (slot 2 3),s.loadSlot (slot 1 3)⟩
private inductive Observation where
  | returned : Nat → Snapshot → Observation
  | error : String → Snapshot → Observation
  deriving DecidableEq
private def context (caller : Nat) := {pairModel.core.context with sender:=caller,value:=0}
private def observe (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s [.word value]) => some (.returned value (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | _ => none
private def approval (s : State) (caller spender amount : Nat) :=
  pairModel.callTargetWithContextTree 5000 (.selector 157198259) (context caller) s [.word spender,.word amount]
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) 1
private def lockAuthorizedSpend : Option Observation := do
  let some first := approval seed 1 3 1 | none
  let .ok (.returned post [.word 1]) := SolI.runWith [] first | none
  observe (pairModel.callTargetWithContextTree 5000 (.selector 599290589) (context 3) post [.word 1,.word 2,.word 1])
/-- Ordinary public approvals frame LP balances and retain all source rejection guards.
    Pre-initialization approvals are accepted by the source. -/
theorem approvalBoundaries :
    observe (approval seed 2 3 7)=some (.returned 1 ⟨1000,1,1001,7,0⟩) ∧
    observe (approval seed 2 3 (R-1))=some (.returned 1 ⟨1000,1,1001,R-1,0⟩) ∧
    observe (approval seed 2 3 0)=some (.returned 1 ⟨1000,1,1001,0,0⟩) ∧
    observe (approval (seed.storeSlot (slot 2 3) 7) 2 3 0)=some (.returned 1 ⟨1000,1,1001,0,0⟩) ∧
    observe (approval seed 2 0 1)=some (.error "ERC20 approval spender must not be the zero address" ⟨1000,1,1001,0,0⟩) ∧
    observe (approval seed 0 3 1)=some (.error "ERC20 approval owner must not be the zero address" ⟨1000,1,1001,0,0⟩) ∧
    observe (approval State.empty 2 3 7)=some (.returned 1 ⟨0,0,0,7,0⟩) ∧
    observe (approval (seed.storeSlot (slot 1 3) 5) 2 3 7)=some (.returned 1 ⟨1000,1,1001,7,5⟩) := by native_decide
/-- The ordinary caller restriction is essential: the unrestricted source model allows
    sender 1 to grant an allowance, after which an operator can debit its locked LP.
    These calls are outside the already stated ordinary environment domain. -/
theorem unrestrictedCallerWitness :
    observe (approval seed 1 3 1)=some (.returned 1 ⟨1000,1,1001,0,1⟩) ∧
    lockAuthorizedSpend=some (.returned 1 ⟨999,2,1001,0,0⟩) := by native_decide
end Trading38.Allowance
