import Inv08MainPublicReleaseMetadata
import Inv08MainPublicReleaseStorageCongr
import Inv08MainPublicReleaseFootprint
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

def entryState (c : Context) (state : State) := {state with
  selfBalance:=Shared.addWord (Shared.Account.balanceAt c.accountBalances c.self) c.value,
  worldMutatedSinceAdoption:=true}
def publicEntry (c : Context) (state : State) (tm : Nat) : Runtime :=
  {state:=entryState c state,locals:=[frame tm 0]}
def returnedState (c : Context) (state : State) (tm : Nat) :=
  {finalState (entryState c state) tm with constructorOutput?:=none,rawReturnData?:=none}

theorem readyAtEntry (c : Context) (state : State) (tm : Nat) (h : ExecutionReady state tm) :
    ExecutionReady (entryState c state) tm := by
  have same : (entryState c state).storage=state.storage := rfl
  have middle := afterResolutionStorage state (entryState c state) same tm
  have resolution := (viewStorage state (entryState c state) same 5).releaseReady tm h.resolution
  have purchase := (viewStorage (afterResolution state tm) (afterResolution (entryState c state) tm) middle 1).releaseReady tm h.purchase
  refine ⟨resolution,purchase,?_⟩
  unfold value
  rw [payoutStorage (afterResolution state tm) _ middle 1 tm,payoutStorage state _ same 5 tm]
  exact h.sum

set_option maxHeartbeats 1200000 in
theorem functionCall (n : Nat) (c : Context) (before : State) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (h : ExecutionReady before tm)
    (current : tm≤EnvWord.blockTimestamp.eval c) :
    getter.call (n+76) model.core.table c before [.word tm]=
      some (pure (.returned (returnedState c before tm) [.word (value before tm)])) := by
  have accepts : getter.acceptsValue c.value=true := by
    obtain ⟨_,_,pay,_,_,_⟩ := metadata
    simp [FunctionDef.acceptsValue,pay,zeroValue,wordEq]
  let rt := publicEntry c before tm
  let out := {MainClone.post c {rt with locals:=[]} with state:=finalState (entryState c before) tm}.withFrame
    (frame tm (value before tm))
  have execution := execute n c {rt with locals:=[]} tm fields clone (readyAtEntry c before tm h) current
  change Stmt.eval (n+76) model.core.table c rt body.value=pure (.normal out) at execution
  rw [←publicSource] at execution
  have outputs : getter.collectReturns out=.ok [.word (value before tm)] := by
    obtain ⟨_,_,_,_,_,rs⟩ := metadata
    unfold FunctionDef.collectReturns
    rw [rs]
    simp [collectReturnBindings,collectReturnBindings.collect,out,Runtime.lookupLocal?,Runtime.withFrame,
      frame,LocalEnv.lookup?,Frame.lookup?,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Ty.coerceValue?,Bind.bind,Except.bind]
  unfold FunctionDef.call FunctionDef.evalBodyEntry
  rw [accepts]
  simp only [ite_true,initialFrame]
  change some (Functor.map (getter.callBodyResult before)
    (Stmt.eval (n+76) model.core.table c rt getter.body))=_
  rw [execution]
  change some (pure (getter.callBodyResult before (.normal out)) : SolI CallResult)=_
  simp only [FunctionDef.callBodyResult,outputs,List.map_cons,List.map_nil,Value.untagFixedBytes]
  rfl

theorem selectorCallWithContext (n : Nat) (c : Context) (before : State) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]}) (h : ExecutionReady before tm)
    (current : tm≤EnvWord.blockTimestamp.eval c) :
    model.callTargetWithContextTree (n+76) (.selector 1769983756) c before [.word tm]=
      some (pure (.returned (returnedState c before tm) [.word (value before tm)])) := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree Contract.resolveCallFunction?
  simp only [selectorDispatch]
  exact functionCall n c before tm fields zeroValue clone h current

/-- Pre-call readiness plus finite slot separation gives the public release quote. -/
theorem selectorFromReady (n : Nat) (c : Context) (before : State) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (zeroValue : c.value=0)
    (clone : MainClone.Clone c {state:=before,locals:=[]})
    (resolution : MainRelease.Ready before 5 tm) (purchase : MainRelease.Ready before 1 tm)
    (apart : PurchaseRecordsApart before)
    (sum : MainPreview.payout before 1 tm+MainPreview.payout before 5 tm<R)
    (current : tm≤EnvWord.blockTimestamp.eval c) :
    model.callTargetWithContextTree (n+76) (.selector 1769983756) c before [.word tm]=
      some (pure (.returned (returnedState c before tm)
        [.word (MainPreview.payout before 1 tm+MainPreview.payout before 5 tm)])) := by
  have view := purchaseView before tm apart
  have ready := prepare before tm resolution purchase view sum
  have called := selectorCallWithContext n c before tm fields zeroValue clone ready current
  have quote : value before tm=MainPreview.payout before 1 tm+MainPreview.payout before 5 tm := by
    unfold value
    rw [view.payout tm purchase.preview]
  rw [quote] at called
  exact called

#print axioms selectorCallWithContext
end Inv08.MainPublicRelease
