import Uni04Metadata
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

def entryState (c : Context) (state : State) := {state with
  selfBalance:=Shared.addWord (Shared.Account.balanceAt c.accountBalances c.self) c.value,
  worldMutatedSinceAdoption:=true}
def baseRuntime (c : Context) (state : State) : Runtime := {state:=entryState c state,locals:=[]}
def returnedState (c : Context) (state : State) :=
  {entryState c state with constructorOutput?:=none,rawReturnData?:=none}

theorem functionCall (n : Nat) (c : Context) (before : State) (parent outcome : Nat)
    (zeroValue : c.value=0) (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    getter.call (n+11) model.core.table c before [.word parent,.word outcome]=
      some (pure (.returned (returnedState c before) [.word (childId parent outcome)])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let base := baseRuntime c before
  have execution := getterExecute n c base parent outcome parentFit outcomeFit
  rw [←publicSource] at execution
  have coerced : getter.coerceReturnValues (entry base parent outcome) [.word (childId parent outcome)]=
      .ok [.word (childId parent outcome)] := by
    obtain ⟨_,_,_,_,_,rs⟩ := metadata
    simp [FunctionDef.coerceReturnValues,rs,coerceReturnBindings,coerceReturnBindings.coerce,
      Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Source.Ty.coerceValue?,Bind.bind,Except.bind]
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (getter.callBodyResult before)
    (Stmt.eval (n+11) model.core.table c (entry base parent outcome) getter.body))=_
  rw [execution]
  change some (pure (getter.callBodyResult before (.returned (entry base parent outcome)
    [.word (childId parent outcome)])) : SolI CallResult)=_
  simp only [FunctionDef.callBodyResult,List.isEmpty_cons,Bool.false_eq_true,ite_false,coerced,
    List.map_cons,List.map_nil,Source.Value.untagFixedBytes]
  rfl

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State) (parent outcome : Nat)
    (zeroValue : c.value=0) (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    model.callTargetWithContextTree (n+11) (.selector selector) c before [.word parent,.word outcome]=
      some (pure (.returned (returnedState c before) [.word (childId parent outcome)])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before parent outcome zeroValue parentFit outcomeFit

theorem storagePreserved (c : Context) (state : State) : (returnedState c state).storage=state.storage := rfl

end Uni04
