import Inv08MainPreviewShape
import Inv08MainPreviewStorage
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPreview
open MainExpiry

def q (s : State) (base tm : Nat) := MainExpiry.fromState s base tm
def value (s : State) (base tm : Nat) := MainIntegral.numerator s base tm (q s base tm)
def payout (s : State) (base tm : Nat) := (value s base tm-cursorAt s base)/durationAt s base
structure Ready (s : State) (base tm : Nat) : Prop where
  time : tm<2^48
  forward : throughAt s≤tm
  ordered : settledAt s base≤latestAt s base
  paid : settledAt s base=0 ∨ endAt s base (settledAt s base)≤tm
  sorted : ∀ i j, 0<i → i≤j → j≤latestAt s base → endAt s base i≤endAt s base j
  rateOrder : recordRate s base (q s base tm)≤recordRate s base (latestAt s base)
  fits : value s base tm<R
  cursor : cursorAt s base≤value s base tm
  duration : 0<durationAt s base

theorem Ready.qFit (h : Ready s base tm) : q s base tm<2^48 :=
  lt_of_le_of_lt (Expiry.selectedBoundary _ _ _ _ h.ordered h.paid (fieldFits _ _).1 h.sorted).2.1 (fieldFits _ _).1

def frame (base tm id : Nat) : Frame := [("schedule",scheduleRef base),("until",.word tm),
  ("ethAmount",.word 0),("expiredId",.word id)]
def root (base : Nat) (r : Runtime) (tm id : Nat) := (r.withFrame (frame base tm id)).pushScope.pushScope
def temp (base : Nat) (r : Runtime) (tm id v : Nat) := (root base r tm id).declareLocal tmp (.word v)
def withRef (base : Nat) (r : Runtime) (tm id v : Nat) := (temp base r tm id v).pushScope.declareLocal a0 (scheduleRef base)
def entered (base : Nat) (r : Runtime) (tm id v : Nat) := (withRef base r tm id v).declareLocal a1 (.word tm)
def marked (base : Nat) (r : Runtime) (tm id v ans : Nat) := (entered base r tm id v).declareLocal er (.word ans)
macro "preview_write" : tactic => `(tactic|
  simp [marked,entered,withRef,temp,root,frame,tmp,a0,a1,er,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

theorem aliasEval (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name source : String) (base : Nat)
    (pointer : r.lookupLocal? source=some (scheduleRef base)) :
    Stmt.eval (n+1) t c r (aliasRef name source).value=
      pure (.normal (r.declareLocal name (scheduleRef base))) := by
  have lookup : r.lookupStorageBase? source=some (.slot base scheduleLayout) := by
    simp [Runtime.lookupStorageBase?,pointer,scheduleRef]
  change Stmt.eval _ _ _ _ (.storageAliasFrom name source)=_
  rw [Stmt.eval]
  dsimp only
  rw [lookup]
  rfl

end Inv08.MainPreview
