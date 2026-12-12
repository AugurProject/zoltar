import Inv08MainPublicReleaseExecution
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"until",.uint256,false⟩],[⟨"ethAmount",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"until",.uint256,false⟩] ∧
    fn.returns=[⟨"ethAmount",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

def afterCall (c : Context) (r : Runtime) (tm : Nat) :=
  {MainClone.post c r with state:=finalState r.state tm}

set_option maxHeartbeats 1200000 in
theorem call (n : Nat) (c : Context) (r : Runtime) (tm : Nat) (arg : String) (targets : List String)
    (time : r.lookupLocal? arg=some (.word tm))
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : ExecutionReady r.state tm)
    (current : tm≤EnvWord.blockTimestamp.eval c) :
    Stmt.eval (n+77) model.core.table c r (.internalCall targets key [.var arg])=
      internalCallAssign (afterCall c r tm) targets [.word (value r.state tm)] := by
  let empty := {r with locals:=[]}
  let src := entry empty tm 0
  let amount := value r.state tm
  let dst := entry (afterCall c empty tm) tm amount
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var arg]=pure ([.word tm],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var arg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ time,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word tm] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,entry,frame,empty,Runtime.withFrame]
  have execution := execute n {c with checked:=true} empty tm fields clone h current
  change Stmt.eval _ _ _ src body.value=pure (.normal dst) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  have ret : collectReturnBindingsRef fn.returns dst=.ok [.word amount] := by
    rw [rs]
    simp [collectReturnBindingsRef,collectReturnBindingsRef.collect,dst,Runtime.lookupLocal?,Runtime.withFrame,
      entry,frame,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  have restore : {dst with locals:=r.locals}=afterCall c r tm := by
    simp only [dst,entry,Runtime.withFrame,afterCall,empty,MainClone.post,MainClone.bytes,Runtime.allocMemory]
    rfl
  simp only [internalCallFinish,ret]
  change internalCallAssign {dst with locals:=r.locals} targets [.word amount]=_
  rw [restore]

#print axioms call
end Inv08.MainPublicRelease
