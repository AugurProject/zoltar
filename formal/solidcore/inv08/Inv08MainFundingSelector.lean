import Inv08MainFundingStorageCongr
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

abbrev entryState := MainPublicRelease.entryState
def baseRuntime (c : Context) (state : State) : Runtime := {state:=entryState c state,locals:=[]}
def returnedState (c : Context) (state : State) (kind amount : Nat) (previous : Record) :=
  {(afterCall c (baseRuntime c state) kind amount previous).state with constructorOutput?:=none,rawReturnData?:=none}

theorem readyAtEntry (c : Context) (state : State) (kind amount : Nat) (previous : Record)
    (h : Ready state kind amount previous) : Ready (entryState c state) kind amount previous := by
  exact readyStorage state (entryState c state) rfl kind amount previous h

set_option maxHeartbeats 1200000 in
theorem functionCall (n : Nat) (c : Context) (before : State) (kind amount : Nat) (previous : Record)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (inside : kind<2)
    (current : clockWord c=throughAt before) (h : Ready before kind amount previous) :
    getter.call (n+65) model.core.table c before [.word kind,.word amount]=
      some (pure (.returned (returnedState c before kind amount previous) [])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let base := baseRuntime c before
  let rt := entry base kind amount
  let out := entry (afterCall c base kind amount previous) kind amount
  have execution := execute n c base kind amount previous fields clone inside current (readyAtEntry c before kind amount previous h)
  change Stmt.eval (n+65) model.core.table c rt body.value=pure (.normal out) at execution
  rw [←publicSource] at execution
  have outputs : getter.collectReturns out=.ok [] := by
    obtain ⟨_,_,_,_,_,rs⟩ := metadata
    unfold FunctionDef.collectReturns
    rw [rs]
    rfl
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (getter.callBodyResult before)
    (Stmt.eval (n+65) model.core.table c rt getter.body))=_
  rw [execution]
  change some (pure (getter.callBodyResult before (.normal out)) : SolI CallResult)=_
  simp only [FunctionDef.callBodyResult,outputs,List.map_nil]
  rfl

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State) (kind amount : Nat) (previous : Record)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (inside : kind<2)
    (current : clockWord c=throughAt before) (h : Ready before kind amount previous) :
    model.callTargetWithContextTree (n+65) (.selector 2102794451) c before [.word kind,.word amount]=
      some (pure (.returned (returnedState c before kind amount previous) [])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before kind amount previous fields zeroValue clone inside current h

#print axioms selectorCallWithContext
end Inv08.MainFunding
