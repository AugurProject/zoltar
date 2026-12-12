import Trading38WrappedUpdates
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Motion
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
private def observe (tree : SolI Source.Result) : Option Observation :=
  match SolI.runWith [] tree with
  | .ok (.normal r) => some (.normal (snapshot r.state))
  | .ok (.reverted r (.error reason)) => some (.error reason (snapshot r.state))
  | .ok (.reverted r (.panic code)) => some (.panic code (snapshot r.state))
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
private def invoke (s : State) (k : Kind) (a b amount : Nat) :=
  Stmt.eval 5000 pairModel.core.table context {state:=s,locals:=[]}
    (.internalCall [] (key k) (if k=.transfer then [.word a,.word b,.word amount] else [.word a,.word amount]))
/-- Complete current wrapper calls retain zero-address rejections and checked arithmetic. -/
theorem wrapperBoundaries :
    observe (invoke State.empty .mint 1 0 1000)=some (.normal ⟨1000,0,1000,0⟩) ∧
    observe (invoke seed .mint 1 0 1)=some (.normal ⟨1001,1,1002,0⟩) ∧
    observe (invoke seed .transfer 2 1 1)=some (.normal ⟨1001,0,1001,0⟩) ∧
    observe (invoke seed .transfer 2 2 1)=some (.normal ⟨1000,1,1001,0⟩) ∧
    observe (invoke seed .burn 2 0 1)=some (.normal ⟨1000,0,1000,0⟩) ∧
    observe (invoke State.empty .mint 0 0 1)=some (.error "ERC20 mint receiver must not be the zero address" ⟨0,0,0,0⟩) ∧
    observe (invoke seed .burn 0 0 1)=some (.error "ERC20 burn account must not be the zero address" ⟨1000,1,1001,0⟩) ∧
    observe (invoke seed .transfer 2 0 1)=some (.error "ERC20 transfer receiver must not be the zero address" ⟨1000,1,1001,0⟩) ∧
    observe (invoke seed .transfer 0 2 1)=some (.error "ERC20 transfer sender must not be the zero address" ⟨1000,1,1001,0⟩) ∧
    observe (invoke huge .mint 2 0 1)=some (.panic 17 ⟨1000,R-1001,R-1,0⟩) := by native_decide
private def publicMove (dst amount : Nat) := observePublic
  (pairModel.callTargetWithContextTree 5000 (.selector 2835717307) context seed [.word dst,.word amount])
/-- The current transfer selector observes donations, self-transfers and source rejections. -/
theorem publicBoundaries :
    publicMove 1 1=some (.returned 1 ⟨1001,0,1001,0⟩) ∧
    publicMove 2 1=some (.returned 1 ⟨1000,1,1001,0⟩) ∧
    publicMove 0 1=some (.error "ERC20 transfer receiver must not be the zero address" ⟨1000,1,1001,0⟩) ∧
    publicMove 1 2=some (.error "ERC20 transfer amount exceeds sender balance" ⟨1000,1,1001,0⟩) := by native_decide
end Trading38.Motion
