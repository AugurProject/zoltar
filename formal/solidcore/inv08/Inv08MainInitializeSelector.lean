import Inv08MainInitializeMetadata
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainInitialize

abbrev entryState := MainPublicRelease.entryState
def baseRuntime (c : Context) (state : State) : Runtime := {state:=entryState c state,locals:=[]}
def returnedState (c : Context) (state : State) (dp dr : Nat) :=
  {(afterCall c (baseRuntime c state) dp dr).state with constructorOutput?:=none,rawReturnData?:=none}

set_option maxHeartbeats 1200000 in
theorem functionCall (n : Nat) (c : Context) (before : State) (dp dr : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (fresh : MainPreview.durationAt before 1=0)
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr) (tf : clockWord c<2^48) :
    getter.call (n+65) model.core.table c before [.word dp,.word dr]=
      some (pure (.returned (returnedState c before dp dr) [])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let base := baseRuntime c before
  let rt := entry base dp dr
  let out := entry (afterCall c base dp dr) dp dr
  have execution := execute n c base dp dr fields clone fresh pf rf pp rp tf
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

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State) (dp dr : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (fresh : MainPreview.durationAt before 1=0)
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr) (tf : clockWord c<2^48) :
    model.callTargetWithContextTree (n+65) (.selector 3214721827) c before [.word dp,.word dr]=
      some (pure (.returned (returnedState c before dp dr) [])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before dp dr fields zeroValue clone fresh pf rf pp rp tf

#print axioms selectorCallWithContext
end Inv08.MainInitialize
