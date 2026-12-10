import Inv08MainCheckpointAdvance
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

def Ready (state : State) (tm : Nat) : Prop :=
  MainPreview.throughAt state<tm → MainPublicRelease.ExecutionReady state tm

theorem advanceBranch (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : MainPublicRelease.ExecutionReady r.state (clockWord c))
    (higher : MainPreview.throughAt r.state<clockWord c) :
    Stmt.eval (n+81) model.core.table c (branchRoot r 0) branch.value=
      pure (.returned (branchRoot (MainPublicRelease.afterCall c r (clockWord c)) 0)
        [.word (MainPublicRelease.value r.state (clockWord c))]) := by
  have comparison := compareClock c (branchRoot r 0) fields
  change advanced.value.eval c (branchRoot r 0)=
    pure (.word (if MainPreview.throughAt r.state<clockWord c then 1 else 0),branchRoot r 0) at comparison
  rw [ite_eq_left higher] at comparison
  have selected := Inv32Blocks.branch (n+80) model.core.table c (branchRoot r 0)
    advanced.value advanceBody.value .skip true comparison
  change Stmt.eval (n+81) model.core.table c (branchRoot r 0) branch.value=
    Stmt.eval (n+80) model.core.table c (branchRoot r 0) advanceBody.value at selected
  exact selected.trans (advance n c r fields clone h)

macro "checkpoint_return_write" : tactic => `(tactic|
  simp [root,entry,frame,Runtime.assignNamedValues?,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,
    Runtime.withFrame,Runtime.pushScope,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,
    Frame.lookup?,Frame.assign?,Value.coerceLike?])

set_option maxHeartbeats 1200000 in
theorem capturedAdvance (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : MainPublicRelease.ExecutionReady r.state (clockWord c))
    (higher : MainPreview.throughAt r.state<clockWord c) :
    let next := MainPublicRelease.afterCall c r (clockWord c)
    let paid := MainPublicRelease.value r.state (clockWord c)
    Stmt.eval (n+83) model.core.table c (root r 0) captured.value=pure (.normal (root next paid)) := by
  let t := model.core.table
  let next := MainPublicRelease.afterCall c r (clockWord c)
  let paid := MainPublicRelease.value r.state (clockWord c)
  have P := advanceBranch n c r fields clone h higher
  have B := Inv32FloorFastPath.blockReturned (n+81) t c (root r 0) (branchRoot next 0)
    [branch.value] [.word paid] (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ P)
  have converted := B.trans (congrArg (fun rt => (pure (.returned rt [.word paid]) : SolI Result))
    (branchRootPop next 0))
  change Stmt.eval (n+82) model.core.table c (root r 0) (block [branch]).value=
    pure (.returned (root next 0) [.word paid]) at converted
  change Stmt.eval _ _ _ _ (.captureReturn ["ethAmount"] (block [branch]).value)=_
  rw [Stmt.eval]
  dsimp only
  rw [converted]
  change (match (root next 0).assignNamedValues? ["ethAmount"] [.word paid] with
    | some updated => (pure (.normal updated) : SolI Result)
    | none => pure (.reverted (root next 0) .typeMismatch))=_
  have put : (root next 0).assignNamedValues? ["ethAmount"] [.word paid]=some (root next paid) := by
    checkpoint_return_write
  rw [put]

theorem capturedNoop (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (past : clockWord c≤MainPreview.throughAt r.state) :
    Stmt.eval (n+83) model.core.table c (root r 0) captured.value=pure (.normal (root r 0)) := by
  have P := noAdvanceBranch (n+79) c (branchRoot r 0) fields past
  have B := Inv32Blocks.one (n+81) model.core.table c (root r 0) (branchRoot r 0) branch.value P
  have converted := B.trans (congrArg (fun rt => (pure (.normal rt) : SolI Result)) (branchRootPop r 0))
  exact Inv32Internal.capture _ _ _ _ _ ["ethAmount"] _ converted

end Inv08.MainCheckpoint
