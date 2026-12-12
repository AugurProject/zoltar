import Trading38ReinitPublic
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
private structure ReinitSnapshot where
  locked : Nat
  owner : Nat
  supply : Nat
  entered : Nat
  deriving DecidableEq
private inductive ReinitObservation where
  | error : String → ReinitSnapshot → ReinitObservation
  | empty : ReinitSnapshot → ReinitObservation
  deriving DecidableEq
private def snapshot (s : State) : ReinitSnapshot :=
  ⟨s.loadSlot (balanceSlot 1),s.loadSlot (balanceSlot 2),s.loadSlot 2,s.loadSlot 6⟩
private def seed (flag : Nat) :=
  (((State.empty.storeSlot 2 1001).storeSlot (balanceSlot 1) 1000).storeSlot (balanceSlot 2) 1).storeSlot 6 flag
private def invoke (flag time deadline callValue : Nat) :=
  pairModel.callTargetWithContextTree 50000 (.selector 3359183162)
    {pairModel.core.context with
      sender:=2
      value:=callValue
      blockEnv:={pairModel.core.context.blockEnv with timestamp:=time}}
    (seed flag) [.word 2000,.word 3000,.word 0,.word 2,.word deadline]
private def observe (call : Option (SolI CallResult)) : Option ReinitObservation := do
  let some tree := call | none
  match SolI.runWith [] tree with
  | .ok (.reverted s (.error reason)) => some (.error reason (snapshot s))
  | .ok (.reverted s .empty) => some (.empty (snapshot s))
  | _ => none
-- Distinct public prefix boundaries, including a false low-byte flag with nonzero upper bits.
theorem publicBoundaries :
    observe (invoke 1 100 100 0)=some (.error "Reentrant call" ⟨1000,1,1001,1⟩) ∧
    observe (invoke 0 101 100 0)=some (.error "Deadline expired" ⟨1000,1,1001,0⟩) ∧
    observe (invoke 256 100 100 0)=some (.error "Already initialized" ⟨1000,1,1001,256⟩) ∧
    observe (invoke 0 100 100 1)=some (.empty ⟨1000,1,1001,0⟩) := by native_decide
end Trading38.Reinit
