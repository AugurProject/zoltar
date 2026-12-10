import Inv08MainCloneDecode
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainClone

def selected := model.core.table.lookup? wordKey
theorem present : selected.isSome := by native_decide
def fn := selected.get present
private def signatureCheck : List BindingDecl → List BindingDecl → Bool
  | [⟨"index",.uint256,false⟩,⟨"count",.uint256,false⟩],[⟨"value",.uint256,false⟩] => true
  | _,_ => false

theorem signature : fn.params=[⟨"index",.uint256,false⟩,⟨"count",.uint256,false⟩] ∧
    fn.returns=[⟨"value",.uint256,false⟩] := by
  have h : signatureCheck fn.params fn.returns := by native_decide
  generalize fn.params=ps at *;generalize fn.returns=rs at *
  unfold signatureCheck at h;split at h <;> simp_all

theorem source : fn.body=body.value := by
  have found : model.core.table.lookup? wordKey=some fn := (Option.some_get present).symm
  have shape := wordSource
  rw [found] at shape
  exact Option.some.inj shape

private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem call (n : Nat) (c : Context) (r : Runtime) (indexArg countArg : String) (targets : List String)
    (ix : r.lookupLocal? indexArg=some (.word 0)) (count : r.lookupLocal? countArg=some (.word 1))
    (size : (bytes c r).length=77) :
    Stmt.eval (n+43) model.core.table c r (.internalCall targets wordKey [.var indexArg,.var countArg])=
      internalCallAssign (post c r) targets [.word (prefixWord (bytes c r) 32)] := by
  let empty := {r with locals:=[]}
  let src := boundEntry empty 0
  let value := prefixWord (bytes c r) 32
  let dst := boundEntry (post c empty) value
  have found : model.core.table.lookup? wordKey=some fn := (Option.some_get present).symm
  have args : Expr.evalRefArgList c r [.var indexArg,.var countArg]=pure ([.word 0,.word 1],r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var indexArg,.var countArg]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ ix,Inv32ProductCall.wordArg _ _ _ _ count,pb]
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? fn [.word 0,.word 1] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,BindingDecl.defaultBinding,
      Ty.coerceValue?,Ty.defaultValue,src,boundEntry,empty,Runtime.withFrame]
  have execution := decode n model.core.table {c with checked:=true} empty size
  change Stmt.eval _ _ _ src body.value=pure (.normal dst) at execution
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  have ret : collectReturnBindingsRef fn.returns dst=.ok [.word value] := by
    rw [rs]
    simp [collectReturnBindingsRef,collectReturnBindingsRef.collect,dst,Runtime.lookupLocal?,Runtime.withFrame,
      boundEntry,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  simp only [internalCallFinish,ret]
  rfl

#print axioms call
end Inv08.MainClone
