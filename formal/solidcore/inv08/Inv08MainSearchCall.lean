import Inv08MainSearchExecution
import Inv08SearchBoundaryMath
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainExpiry
open Expiry
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"schedule",.uint256,true⟩,⟨"timestamp",.uint256,false⟩],[⟨"_ret0",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"schedule",.uint256,true⟩,⟨"timestamp",.uint256,false⟩] ∧
    fn.returns=[⟨"_ret0",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

def fromState (state : State) (base tm : Nat) := selected (endAt state base) tm (settledAt state base) (latestAt state base)

theorem call (n : Nat) (c : Context) (r : Runtime) (base tm : Nat) (scheduleArg timeArg : String) (targets : List String)
    (pointer : r.lookupLocal? scheduleArg=some (scheduleRef base))
    (time : r.lookupLocal? timeArg=some (.word tm)) (fit : tm<2^48)
    (ordered : settledAt r.state base≤latestAt r.state base)
    (paid : settledAt r.state base=0 ∨ endAt r.state base (settledAt r.state base)≤tm) :
    Stmt.eval (n+58) model.core.table c r (.internalCall targets key [.var scheduleArg,.var timeArg])=
      internalCallAssign r targets [.word (fromState r.state base tm)] := by
  let empty := {r with locals:=[]}
  let src := entry base empty tm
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
      Ty.coerceValue?,Ty.defaultValue,src,entry,empty,Runtime.withFrame,scheduleRef]
  have execution := execute n model.core.table {c with checked:=true} empty base tm (settledAt r.state base) (latestAt r.state base)
    rfl fit rfl rfl ordered paid (fieldFits _ _).1
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,
    empty,entry,Runtime.withFrame,fromState]

/-- The current generated helper selects the greatest funded expiry reached by
its timestamp. Only funded IDs need to be ordered; later mapping entries may be zero. -/
theorem correct (n : Nat) (c : Context) (r : Runtime) (base tm : Nat) (scheduleArg timeArg : String) (targets : List String)
    (pointer : r.lookupLocal? scheduleArg=some (scheduleRef base))
    (time : r.lookupLocal? timeArg=some (.word tm)) (fit : tm<2^48)
    (ordered : settledAt r.state base≤latestAt r.state base)
    (paid : settledAt r.state base=0 ∨ endAt r.state base (settledAt r.state base)≤tm)
    (sorted : ∀ i j, 0<i → i≤j → j≤latestAt r.state base → endAt r.state base i≤endAt r.state base j) :
    ∃ q, Stmt.eval (n+58) model.core.table c r (.internalCall targets key [.var scheduleArg,.var timeArg])=
      internalCallAssign r targets [.word q] ∧ settledAt r.state base≤q ∧ q≤latestAt r.state base ∧
      ∀ i, 0<i → i≤latestAt r.state base → (endAt r.state base i≤tm ↔ i≤q) :=
  ⟨fromState r.state base tm,call n c r base tm scheduleArg timeArg targets pointer time fit ordered paid,
    selectedBoundary _ _ _ _ ordered paid (fieldFits _ _).1 sorted⟩

#print axioms correct
end Inv08.MainExpiry
