import Inv08MainPublicPreviewExecution
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"until",.uint256,false⟩],[⟨"ethAmount",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"until",.uint256,false⟩] ∧
    fn.returns=[⟨"ethAmount",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

theorem call (n : Nat) (c : Context) (r : Runtime) (tm : Nat) (arg : String) (targets : List String)
    (time : r.lookupLocal? arg=some (.word tm))
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (h : Ready r.state tm) :
    Stmt.eval (n+68) Inv08.model.core.table c r (.internalCall targets key [.var arg])=
      internalCallAssign r targets [.word (value r.state tm)] := by
  let empty := {r with locals:=[]}
  let src := empty.withFrame (frame tm)
  have found : Inv08.model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var arg]=pure ([.word tm],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var arg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ time,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word tm] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,frame,empty,Runtime.withFrame]
  have execution := execute n {c with checked:=true} empty tm fields h
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,
    empty,frame,Runtime.withFrame]

#print axioms call
end Inv08.MainPublicPreview
