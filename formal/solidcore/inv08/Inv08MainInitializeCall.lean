import Inv08MainInitializeExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"purchaseFeePeriod",.uint256,false⟩,⟨"resolutionFeePeriod",.uint256,false⟩],[] => true
  | _,_ => false

theorem signature : fn.params=[⟨"purchaseFeePeriod",.uint256,false⟩,⟨"resolutionFeePeriod",.uint256,false⟩] ∧
    fn.returns=[] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

set_option maxHeartbeats 1200000 in
theorem call (n : Nat) (c : Context) (r : Runtime) (targets : List String) (dp dr : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (fresh : MainPreview.durationAt r.state 1=0)
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr) (tf : clockWord c<2^48)
    (P : r.lookupLocal? "purchaseFeePeriod"=some (.word dp))
    (R : r.lookupLocal? "resolutionFeePeriod"=some (.word dr)) :
    Stmt.eval (n+66) model.core.table c r
      (.internalCall targets key [.var "purchaseFeePeriod",.var "resolutionFeePeriod"])=
      internalCallAssign (afterCall c r dp dr) targets [] := by
  let empty := {r with locals:=[]}
  let src := entry empty dp dr
  let dst := entry (afterCall c empty dp dr) dp dr
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word dp,.word dr] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,src,entry,frame,empty,Runtime.withFrame,
      Ty.coerceValue?,Option.bind]
  have execution := execute n {c with checked:=true} empty dp dr fields clone fresh pf rf pp rp tf
  change Stmt.eval _ _ _ src body.value=pure (.normal dst) at execution
  rw [←source] at execution
  have args : Expr.evalRefArgList c r [.var "purchaseFeePeriod",.var "resolutionFeePeriod"]=
      pure ([.word dp,.word dr],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var "purchaseFeePeriod",.var "resolutionFeePeriod"]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ P,Inv32ProductCall.wordArg _ _ _ _ R,pb]
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  have ret : collectReturnBindingsRef fn.returns dst=.ok [] := by rw [rs];rfl
  have restore : {dst with locals:=r.locals}=afterCall c r dp dr := by
    simp only [dst,entry,Runtime.withFrame,afterCall,empty,MainClone.post,MainClone.bytes,Runtime.allocMemory]
    rfl
  simp only [internalCallFinish,ret]
  change internalCallAssign {dst with locals:=r.locals} targets []=_
  rw [restore]

#print axioms call
end Inv08.MainInitialize
