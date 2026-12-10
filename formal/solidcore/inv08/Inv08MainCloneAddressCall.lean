import Inv08MainCloneAddressExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCloneAddress
open MainClone

private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"index",.uint256,false⟩,⟨"count",.uint256,false⟩],[⟨"_ret0",.address,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"index",.uint256,false⟩,⟨"count",.uint256,false⟩] ∧
    fn.returns=[⟨"_ret0",.address,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem call (n : Nat) (c : Context) (r : Runtime) (indexArg countArg : String) (targets : List String)
    (ix : r.lookupLocal? indexArg=some (.word 0)) (count : r.lookupLocal? countArg=some (.word 1))
    (size : (bytes c r).length=77) :
    Stmt.eval (n+49) model.core.table c r (.internalCall targets key [.var indexArg,.var countArg])=
      internalCallAssign (post c r) targets [.word (address c r)] := by
  let empty := {r with locals:=[]}
  let src := entry empty
  let value := address c r
  let dst := entry (post c empty)
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var indexArg,.var countArg]=pure ([.word 0,.word 1],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var indexArg,.var countArg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ ix,Inv32ProductCall.wordArg _ _ _ _ count,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word 0,.word 1] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,entry,frame,empty,Runtime.withFrame]
  have execution := execute n {c with checked:=true} empty size
  change Stmt.eval _ _ _ src body.value=pure (.returned dst [.word value]) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,
    post,bytes,Runtime.allocMemory]
  rfl

#print axioms call
end Inv08.MainCloneAddress
