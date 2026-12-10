import Inv08MainCheckpointMetadata
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainCheckpoint

abbrev entryState := MainPublicRelease.entryState
def baseRuntime (c : Context) (state : State) : Runtime := {state:=entryState c state,locals:=[]}
def returnedState (c : Context) (state : State) :=
  {(afterCall c (baseRuntime c state)).state with constructorOutput?:=none,rawReturnData?:=none}

theorem amountAtEntry (c : Context) (state : State) : resultAmount c (entryState c state)=resultAmount c state := by
  have same : (entryState c state).storage=state.storage := rfl
  have view := MainPublicRelease.viewStorage state (entryState c state) same 1
  unfold resultAmount
  rw [view.through]
  split
  · have middle := MainPublicRelease.afterResolutionStorage state (entryState c state) same (clockWord c)
    unfold MainPublicRelease.value
    rw [MainPublicRelease.payoutStorage (MainPublicRelease.afterResolution state (clockWord c)) _ middle,
      MainPublicRelease.payoutStorage state _ same]
  · rfl

theorem readyAtEntry (c : Context) (state : State) (ready : Ready state (clockWord c)) :
    Ready (entryState c state) (clockWord c) := by
  intro higher
  have view := MainPublicRelease.viewStorage state (entryState c state) rfl 1
  rw [view.through] at higher
  exact MainPublicRelease.readyAtEntry c state (clockWord c) (ready higher)

set_option maxHeartbeats 1200000 in
theorem functionCall (n : Nat) (c : Context) (before : State)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (ready : Ready before (clockWord c)) :
    getter.call (n+86) model.core.table c before []=
      some (pure (.returned (returnedState c before) [.word (resultAmount c before)])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let base := baseRuntime c before
  let rt := entry base 0
  let out := entry (afterCall c base) (resultAmount c before)
  have execution := execute n c base fields clone (readyAtEntry c before ready)
  have amount : resultAmount c base.state=resultAmount c before := amountAtEntry c before
  rw [amount] at execution
  change Stmt.eval (n+86) model.core.table c rt body.value=pure (.normal out) at execution
  rw [←publicSource] at execution
  have outputs : getter.collectReturns out=.ok [.word (resultAmount c before)] := by
    obtain ⟨_,_,_,_,_,rs⟩ := metadata
    unfold FunctionDef.collectReturns
    rw [rs]
    simp [collectReturnBindings,collectReturnBindings.collect,out,Runtime.lookupLocal?,Runtime.withFrame,
      entry,frame,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (getter.callBodyResult before)
    (Stmt.eval (n+86) model.core.table c rt getter.body))=_
  rw [execution]
  change some (pure (getter.callBodyResult before (.normal out)) : SolI CallResult)=_
  simp only [FunctionDef.callBodyResult,outputs,List.map_cons,List.map_nil,Value.untagFixedBytes]
  rfl

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (ready : Ready before (clockWord c)) :
    model.callTargetWithContextTree (n+86) (.selector 3267675585) c before []=
      some (pure (.returned (returnedState c before) [.word (resultAmount c before)])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before fields zeroValue clone ready

#print axioms selectorCallWithContext
end Inv08.MainCheckpoint
