import Uni04Selector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

abbrev publicKey := "__internal_getChildUniverseId(uint248,uint256)#[SolidCore.Solidity.Ty.uint 248, SolidCore.Solidity.Ty.uint 256]"
theorem publicLinked : ∃ fn,model.core.table.lookup? publicKey=some fn ∧
    fn.params=Inv32Internal.wordBindings ["universeId","outcomeIndex"] ∧
    fn.returns=Inv32Internal.wordBindings ["_ret0"] ∧ fn.body=getterBody.value :=
  Inv32Internal.linkedOfCheck _ _ _ _ getterBody (by native_decide)

theorem publicInternalCall (n : Nat) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentArg outcomeArg : String) (targets : List String) (parentFit : parent<2^248) (outcomeFit : outcome<R)
    (pl : r.lookupLocal? parentArg=some (.word parent)) (ol : r.lookupLocal? outcomeArg=some (.word outcome)) :
    Stmt.eval (n+12) model.core.table c r (.internalCall targets publicKey [.var parentArg,.var outcomeArg])=
      internalCallAssign r targets [.word (childId parent outcome)] := by
  obtain ⟨fn,found,ps,rs,source⟩ := publicLinked
  let empty := {r with locals:=[]}
  let src := entry empty parent outcome
  have args := Inv32ProductCall.args c r parentArg outcomeArg parent outcome pl ol
  have enter : internalCallEnter? fn [.word parent,.word outcome] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [Inv32Internal.wordBindings,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,
      BindingDecl.defaultBinding,Source.Ty.coerceValue?,Source.Ty.defaultValue,src,entry,empty,Runtime.withFrame,frame]
  have execution := getterExecute n {c with checked:=true} empty parent outcome parentFit outcomeFit
  rw [←source] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Inv32Internal.wordBindings,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
    Source.Ty.coerceValue?,Bind.bind,Except.bind,empty,entry,Runtime.withFrame]

end Uni04
