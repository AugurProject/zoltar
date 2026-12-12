import Trading38ActualUpdates
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
private structure Snapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  entered : Nat
  deriving DecidableEq
private def snapshot (s : State) : Snapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,s.loadSlot 6⟩
private inductive Observation where
  | normal : Snapshot → Observation
  | returned : Nat → Snapshot → Observation
  | error : String → Snapshot → Observation
  | panic : Nat → Snapshot → Observation
  deriving DecidableEq
private def context := {pairModel.core.context with sender:=2,value:=0}
private def update (s : State) (src dst amount : Nat) :=
  Stmt.eval 5000 pairModel.core.table context {state:=s,locals:=[]}
    (.internalCall [] updateKey [.word src,.word dst,.word amount])
private def observe (tree : SolI Source.Result) : Option Observation :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some (.normal (snapshot r.state))
  | .ok (.reverted r (.error reason)) => some (.error reason (snapshot r.state))
  | .ok (.reverted r (.panic code)) => some (.panic code (snapshot r.state))
  | _ => none
private def normalState (tree : SolI Source.Result) : Option State :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some r.state
  | _ => none
private def observePublic (tree : Option (SolI CallResult)) : Option Observation := do
  let some tree := tree | none
  match SolI.runWith [] tree with
  | .ok (.returned s [.word value]) => some (.returned value (snapshot s))
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | .ok (.reverted s (.panic code)) => some (.panic code (snapshot s))
  | _ => none
private def seed := ((State.empty.storeSlot 2 1001).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) 1
private def huge := ((State.empty.storeSlot 2 (R-1)).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) (R-1001)
private def twoMints (recipient : Nat) : Option Observation := do
  let s ← normalState (update State.empty 0 1 1000)
  observe (update s 0 recipient 1)
private def transferFrom (amount : Nat) := observePublic
  (pairModel.callTargetWithContextTree 5000 (.selector 599290589) context seed [.word 1,.word 2,.word amount])
private def callInitialize (s : State) := observePublic
  (pairModel.callTargetWithContextTree 5000 (.selector 3359183162) context s
    [.word 2000,.word 3000,.word 0,.word 2,.word (R-1)])
private def reinitializeAfterBurn : Option Observation := do
  let s ← normalState (update seed 2 0 1)
  callInitialize s
private def reinitializeAtLock : Option Observation := do
  let first ← normalState (update State.empty 0 1 1000)
  let second ← normalState (update first 0 1 1)
  callInitialize second
/-- Current generated update and public selector witnesses. The seed models represented LP
    state; these do not assert execution of the complete initial-liquidity transaction. -/
theorem boundaries :
    twoMints 2=some (.normal ⟨1000,1,1001,0⟩) ∧
    twoMints 1=some (.normal ⟨1001,0,1001,0⟩) ∧
    observe (update seed 2 1 1)=some (.normal ⟨1001,0,1001,0⟩) ∧
    observe (update seed 2 2 1)=some (.normal ⟨1000,1,1001,0⟩) ∧
    observe (update seed 2 0 1)=some (.normal ⟨1000,0,1000,0⟩) ∧
    observe (update seed 2 0 2)=some (.error "ERC20 transfer amount exceeds sender balance" ⟨1000,1,1001,0⟩) ∧
    observe (update huge 0 2 1)=some (.panic 17 ⟨1000,R-1001,R-1,0⟩) ∧
    transferFrom 0=some (.returned 1 ⟨1000,1,1001,0⟩) ∧
    transferFrom 1=some (.error "ERC20 transfer amount exceeds spender allowance" ⟨1000,1,1001,0⟩) ∧
    reinitializeAfterBurn=some (.error "Already initialized" ⟨1000,0,1000,0⟩) ∧
    reinitializeAtLock=some (.error "Already initialized" ⟨1001,0,1001,0⟩) := by native_decide
end Trading38
