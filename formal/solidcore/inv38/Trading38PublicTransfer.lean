import Trading38TransferBody
import CheckedWordCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Transfer
open Inv39
def callContext (sender self : Nat) := {pairModel.core.context with sender,self}
theorem resolve (m : TypeCheck.CheckedContract) (f : FunctionDef) (name : String)
    (args : List Source.Value) (frame : Frame) (found : m.core.findFunctionByName? name=some f)
    (fit : f.initialFrame? args=some frame) : m.core.resolveCallFunction? (.name name) args=some f := by
  obtain ⟨ok,before,after,parts,skip⟩ := List.find?_eq_some_iff_append.mp found
  apply List.find?_eq_some_iff_append.mpr
  exact ⟨by simp [ok,fit],before,after,parts,by intro other mem; have absent := skip other mem; simp_all⟩
theorem publicTransfer (s : State) (A : Nat → Prop) (b : Balances) (src dst val self : Nat)
    (sv : src<2^160) (dv : dst<2^160) (sn : src≠0) (dn : dst≠0) (S : A src) (D : A dst)
    (sep : Separation A) (book : Books A s b) (enough : val≤balance src b) (fit : total b<R) :
    ∃ post, TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") (callContext src self) s [.word dst,.word val] =
      some (.returned post [.word 1]) ∧ Books A post (move src dst val b) := by
  obtain ⟨f,found,ps,rs,bd⟩ := publicLink
  let c := callContext src self
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word dst,.word val] = some [("to",.word dst),("value",.word val),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : f.acceptsValue c.value=true := by simp [c,callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  have beginCall : f.evalBodyEntry 50000 pairModel.core.table c s [.word dst,.word val] =
      some (Stmt.eval 50000 pairModel.core.table c (start r dst val) f.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left ok,frame]; rfl
  obtain ⟨out,ev,books⟩ := body 49983 c r A b dst val sv dv sn dn S D sep (Books.ofStorageEq (s:=s) rfl book) enough fit ⟨currentLayout.balances,currentLayout.supply,currentLayout.transfer⟩
  let post := {out.state with constructorOutput? := none, rawReturnData? := none}
  refine ⟨post,?_,Books.ofStorageEq (s:=out.state) rfl books⟩
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolve _ _ _ _ _ found frame]
  change f.call? 50000 pairModel.core.table c s [.word dst,.word val] = _
  unfold FunctionDef.call? FunctionDef.call
  rw [beginCall,bd,ev]
  change some (f.callBodyResult s (.returned out [.word 1]))=_
  simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,coerceReturnBindings,coerceReturnBindings.coerce,
    rs,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,Value.untagFixedBytes,wordEq,post]
end Trading38.Transfer
