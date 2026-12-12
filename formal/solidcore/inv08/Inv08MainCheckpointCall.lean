import Inv08MainCheckpointExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCheckpoint

private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [],[⟨"ethAmount",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[] ∧ fn.returns=[⟨"ethAmount",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

set_option maxHeartbeats 1200000 in
theorem call (n : Nat) (c : Context) (r : Runtime) (targets : List String)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (ready : Ready r.state (clockWord c)) :
    Stmt.eval (n+87) model.core.table c r (.internalCall targets key [])=
      internalCallAssign (afterCall c r) targets [.word (resultAmount c r.state)] := by
  let empty := {r with locals:=[]}
  let src := entry empty 0
  let amount := resultAmount c r.state
  let dst := entry (afterCall c empty) amount
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.defaultBinding,Ty.defaultValue,src,entry,frame,empty,Runtime.withFrame]
  have execution := execute n {c with checked:=true} empty fields clone ready
  change Stmt.eval _ _ _ src body.value=pure (.normal dst) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ [] _ _ _ (by rfl) found enter execution]
  have ret : collectReturnBindingsRef fn.returns dst=.ok [.word amount] := by
    rw [rs]
    simp [collectReturnBindingsRef,collectReturnBindingsRef.collect,dst,Runtime.lookupLocal?,Runtime.withFrame,
      entry,frame,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  have restore : {dst with locals:=r.locals}=afterCall c r := by
    by_cases higher : MainPreview.throughAt r.state<clockWord c
    · simp only [dst,entry,Runtime.withFrame,afterCall,empty,ite_eq_left higher,MainPublicRelease.afterCall,
        MainClone.post,MainClone.bytes,Runtime.allocMemory]
      rfl
    · simp only [dst,entry,Runtime.withFrame,afterCall,empty,ite_eq_right higher,
        MainClone.post,MainClone.bytes,Runtime.allocMemory]
      rfl
  simp only [internalCallFinish,ret]
  change internalCallAssign {dst with locals:=r.locals} targets [.word amount]=_
  rw [restore]

#print axioms call
end Inv08.MainCheckpoint
