import Uni04LibraryExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

theorem signature : helper.params=Inv32Internal.wordBindings ["universeId","outcomeIndex"] ∧
    helper.returns=Inv32Internal.wordBindings ["_ret0"] := by
  constructor
  · apply Inv32Internal.wordBindingsOf
    native_decide
  · apply Inv32Internal.wordBindingsOf
    native_decide

theorem libraryCall (n : Nat) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentArg outcomeArg : String) (targets : List String) (parentFit : parent<2^248) (outcomeFit : outcome<R)
    (pl : r.lookupLocal? parentArg=some (.word parent)) (ol : r.lookupLocal? outcomeArg=some (.word outcome)) :
    Stmt.eval (n+7) model.core.table c r (.internalCall targets helperKey [.var parentArg,.var outcomeArg])=
      internalCallAssign r targets [.word (childId parent outcome)] := by
  let empty := {r with locals:=[]}
  let src := entry empty parent outcome
  have found : model.core.table.lookup? helperKey=some helper := (Option.some_get helperPresent).symm
  have args := Inv32ProductCall.args c r parentArg outcomeArg parent outcome pl ol
  obtain ⟨ps,rs⟩ := signature
  have enter : internalCallEnter? helper [.word parent,.word outcome] r=some (src,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [Inv32Internal.wordBindings,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,
      BindingDecl.defaultBinding,Source.Ty.coerceValue?,Source.Ty.defaultValue,src,entry,empty,Runtime.withFrame,frame]
  have execution := libraryExecute n model.core.table {c with checked:=true} empty parent outcome parentFit outcomeFit
  rw [←helperSource] at execution
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter execution]
  simp [internalCallFinish,rs,coerceReturnBindingsRef,coerceReturnBindingsRef.coerce,
    Inv32Internal.wordBindings,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
    Source.Ty.coerceValue?,Bind.bind,Except.bind,empty,entry,Runtime.withFrame]

end Uni04
