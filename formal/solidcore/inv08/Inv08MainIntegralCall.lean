import Inv08MainIntegralExecution
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainIntegral
open MainExpiry
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"schedule",.uint256,true⟩,⟨"timestamp",.uint256,false⟩,⟨"expiredId",.uint256,false⟩],[⟨"_ret0",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"schedule",.uint256,true⟩,⟨"timestamp",.uint256,false⟩,⟨"expiredId",.uint256,false⟩] ∧
    fn.returns=[⟨"_ret0",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

theorem call (n : Nat) (c : Context) (r : Runtime) (base tm id : Nat)
    (scheduleArg timeArg idArg : String) (targets : List String)
    (pointer : r.lookupLocal? scheduleArg=some (scheduleRef base))
    (time : r.lookupLocal? timeArg=some (.word tm)) (localId : r.lookupLocal? idArg=some (.word id))
    (tf : tm<2^48) (idf : id<2^48)
    (ordered : recordRate r.state base id≤recordRate r.state base (latestAt r.state base))
    (fits : numerator r.state base tm id<R) :
    Stmt.eval (n+4) model.core.table c r (.internalCall targets key [.var scheduleArg,.var timeArg,.var idArg])=
      internalCallAssign r targets [.word (numerator r.state base tm id)] := by
  let empty := {r with locals:=[]}
  let src := entry base empty tm id
  have found : model.core.table.lookup? key=some fn := (Option.some_get present).symm
  have ref : Expr.evalRefArg c r (.var scheduleArg)=pure (scheduleRef base,r) := by
    simp [Expr.evalRefArg,Runtime.lookupStorageBase?,pointer,scheduleRef,StorageBase.toRefValue]
  have args : Expr.evalRefArgList c r [.var scheduleArg,.var timeArg,.var idArg]=
      pure ([scheduleRef base,.word tm,.word id],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var scheduleArg,.var timeArg,.var idArg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,ref,
      Inv32ProductCall.wordArg _ _ _ _ time,Inv32ProductCall.wordArg _ _ _ _ localId,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [scheduleRef base,.word tm,.word id] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,entry,empty,Runtime.withFrame,scheduleRef]
  have execution := execute n model.core.table {c with checked:=true} empty base tm id tf idf ordered fits
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,
    empty,entry,Runtime.withFrame]

#print axioms call
end Inv08.MainIntegral
