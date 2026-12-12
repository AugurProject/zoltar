import Inv08MainPublicPreviewMetadata
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicPreview

def entryState (c : Context) (state : State) := {state with
  selfBalance:=Shared.addWord (Shared.Account.balanceAt c.accountBalances c.self) c.value,
  worldMutatedSinceAdoption:=true}
def publicEntry (c : Context) (state : State) (tm : Nat) : Runtime :=
  {state:=entryState c state,locals:=[frame tm]}
def returnedState (c : Context) (state : State) :=
  {entryState c state with constructorOutput?:=none,rawReturnData?:=none}

private theorem privateReadyAtEntry (c : Context) (state : State) (base tm : Nat)
    (h : MainPreview.Ready state base tm) : MainPreview.Ready (entryState c state) base tm :=
  ⟨h.time,h.forward,h.ordered,h.paid,h.sorted,h.rateOrder,h.fits,h.cursor,h.duration⟩
theorem readyAtEntry (c : Context) (state : State) (tm : Nat) (h : Ready state tm) :
    Ready (entryState c state) tm :=
  ⟨privateReadyAtEntry c state 1 tm h.purchase,privateReadyAtEntry c state 5 tm h.resolution,h.sum⟩

theorem functionCall (n : Nat) (c : Context) (before : State) (tm : Nat)
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0) (h : Ready before tm) :
    getter.call (n+67) Inv08.model.core.table c before [.word tm]=
      some (pure (.returned (returnedState c before) [.word (value before tm)])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let rt := publicEntry c before tm
  have execution := execute n c {rt with locals:=[]} tm fields (readyAtEntry c before tm h)
  change Stmt.eval (n+67) Inv08.model.core.table c rt body.value=
    pure (.returned rt [.word (value before tm)]) at execution
  rw [←publicSource] at execution
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (getter.callBodyResult before)
    (Stmt.eval (n+67) Inv08.model.core.table c rt getter.body))=_
  rw [execution]
  have finish : getter.callBodyResult before (.returned rt [.word (value before tm)])=
      .returned (returnedState c before) [.word (value before tm)] := by
    obtain ⟨_,_,_,_,_,rs⟩ := metadata
    simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,rs,coerceReturnBindings,
      coerceReturnBindings.coerce,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind,Value.untagFixedBytes,rt,publicEntry,returnedState]
  change some (pure (getter.callBodyResult before (.returned rt [.word (value before tm)])) : SolI CallResult)=_
  rw [finish]

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State) (tm : Nat)
    (fields : c.storageFields=Inv08.model.core.context.storageFields) (zeroValue : c.value=0) (h : Ready before tm) :
    Inv08.model.callTargetWithContextTree (n+67) (.selector 3274989370) c before [.word tm]=
      some (pure (.returned (returnedState c before) [.word (value before tm)])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before tm fields zeroValue h

theorem selectorCall (n : Nat) (before : State) (tm : Nat) (h : Ready before tm) :
    Inv08.model.callTree (n+67) (.selector 3274989370) before [.word tm]=
      some (pure (.returned (returnedState Inv08.model.core.context before) [.word (value before tm)])) := by
  unfold TypeCheck.CheckedContract.callTree Contract.call Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n Inv08.model.core.context before tm rfl rfl h

theorem storagePreserved (c : Context) (state : State) : (returnedState c state).storage=state.storage := rfl

#print axioms selectorCall
end Inv08.MainPublicPreview
