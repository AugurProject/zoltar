import Inv08MainCloneLedgerExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCloneLedger
open MainClone

private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [],[⟨"_ret0",.address,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[] ∧ fn.returns=[⟨"_ret0",.address,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

theorem call (n : Nat) (c : Context) (r : Runtime) (targets : List String)
    (size : (bytes c r).length=77) :
    Stmt.eval (n+54) model.core.table c r (.internalCall targets ledgerKey [])=
      internalCallAssign (post c r) targets [.word (MainCloneAddress.address c r)] := by
  let empty := {r with locals:=[]}
  let src := entry empty
  let value := MainCloneAddress.address c r
  let dst := entry (post c empty)
  have found : model.core.table.lookup? ledgerKey=some fn := (Option.some_get present).symm
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.defaultBinding,Ty.defaultValue,src,entry,frame,empty,Runtime.withFrame]
  have execution := execute n {c with checked:=true} empty size
  change Stmt.eval _ _ _ src body.value=pure (.returned dst [.word value]) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ [] _ _ _ (by rfl) found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,
    post,bytes,Runtime.allocMemory]
  rfl

#print axioms call
end Inv08.MainCloneLedger
