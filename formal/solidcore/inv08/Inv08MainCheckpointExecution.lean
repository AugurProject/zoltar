import Inv08MainCheckpointBranches
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

def resultAmount (c : Context) (state : State) :=
  if MainPreview.throughAt state<clockWord c then MainPublicRelease.value state (clockWord c) else 0
def afterCall (c : Context) (r : Runtime) :=
  let copied := MainClone.post c r
  if MainPreview.throughAt r.state<clockWord c then MainPublicRelease.afterCall c copied (clockWord c) else copied

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (ready : Ready r.state (clockWord c)) :
    Stmt.eval (n+86) model.core.table c (entry r 0) body.value=
      pure (.normal (entry (afterCall c r) (resultAmount c r.state))) := by
  let t := model.core.table
  let src := entry r 0
  let copied := MainClone.post c r
  let dst := entry (afterCall c r) (resultAmount c r.state)
  have auth := MainCloneAuthority.authorized (n+26) c (root r 0) clone
  have commute : MainClone.post c (root r 0)=root copied 0 := rfl
  rw [commute] at auth
  have B : Stmt.eval (n+83) t c (root copied 0) captured.value=
      pure (.normal (root (afterCall c r) (resultAmount c r.state))) := by
    by_cases higher : MainPreview.throughAt r.state<clockWord c
    · have h := capturedAdvance n c copied fields clone (ready higher) higher
      have state : copied.state=r.state := rfl
      rw [state] at h
      simpa only [afterCall,resultAmount,ite_eq_left higher] using h
    · have h := capturedNoop n c copied fields (Nat.not_lt.mp higher)
      simpa only [afterCall,resultAmount,ite_eq_right higher] using h
  have nilStep : Stmt.evalList (n+83) t c (root (afterCall c r) (resultAmount c r.state)) []=
      pure (.normal (root (afterCall c r) (resultAmount c r.state))) := by rw [Stmt.evalList]
  have M := Inv32Hoist.block (n+83) t c src.pushScope.pushScope
    (root (afterCall c r) (resultAmount c r.state)) _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ auth).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] B).trans nilStep))
  change Stmt.eval (n+84) t c src.pushScope.pushScope modifiers.value=pure (.normal dst.pushScope.pushScope) at M
  have N := Inv32Hoist.block (n+84) t c src.pushScope dst.pushScope.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] M).trans (by rw [Stmt.evalList]))
  have S : Stmt.eval (n+85) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32Hoist.block _ _ _ _ dst.pushScope _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] N).trans (by rw [Stmt.evalList];rfl)))

#print axioms execute
end Inv08.MainCheckpoint
