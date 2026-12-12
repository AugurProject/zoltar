import Inv08MainReleaseExecution
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"schedule",.uint256,true⟩,⟨"until",.uint256,false⟩],[⟨"ethAmount",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"schedule",.uint256,true⟩,⟨"until",.uint256,false⟩] ∧
    fn.returns=[⟨"ethAmount",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

def afterCall (r : Runtime) (base tm : Nat) :=
  {r with state:=releaseState r.state base (payout r.state base tm) (q r.state base tm)}

theorem call (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (scheduleArg timeArg : String) (targets : List String)
    (pointer : r.lookupLocal? scheduleArg=some (scheduleRef base))
    (time : r.lookupLocal? timeArg=some (.word tm))
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state base tm) :
    Stmt.eval (n+69) model.core.table c r (.internalCall targets key [.var scheduleArg,.var timeArg])=
      internalCallAssign (afterCall r base tm) targets [.word (payout r.state base tm)] := by
  let empty := {r with locals:=[]}
  let src := empty.withFrame (frame base tm 0)
  let paid := payout r.state base tm
  let id := q r.state base tm
  let dst := {empty with state:=releaseState r.state base paid id}.withFrame (frame base tm paid)
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have ref : Expr.evalRefArg c r (.var scheduleArg)=pure (scheduleRef base,r) := by
    simp [Expr.evalRefArg,Runtime.lookupStorageBase?,pointer,scheduleRef,StorageBase.toRefValue]
  have args : Expr.evalRefArgList c r [.var scheduleArg,.var timeArg]=pure ([scheduleRef base,.word tm],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var scheduleArg,.var timeArg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,ref,
      Inv32ProductCall.wordArg _ _ _ _ time,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [scheduleRef base,.word tm] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,frame,empty,Runtime.withFrame,scheduleRef]
  have execution := execute n {c with checked:=true} empty base tm fields h
  change Stmt.eval _ _ _ src body.value=pure (.normal dst) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  have ret : collectReturnBindingsRef fn.returns dst=.ok [.word paid] := by
    rw [rs]
    simp [collectReturnBindingsRef,collectReturnBindingsRef.collect,dst,Runtime.lookupLocal?,Runtime.withFrame,
      frame,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  simp only [internalCallFinish,ret]
  rfl

#print axioms call
end Inv08.MainRelease
