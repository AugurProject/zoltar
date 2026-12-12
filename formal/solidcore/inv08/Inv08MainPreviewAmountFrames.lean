import Inv08MainPreviewQuote
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPreview

def outputFrame (base : Nat) (r : Runtime) (tm id v : Nat) := (temp base r tm id id).pushScope.declareLocal out0 (.word v)
def withDuration (base : Nat) (r : Runtime) (tm id v : Nat) :=
  (outputFrame base r tm id v).pushScope.declareLocal dur (.word (durationAt r.state base))
def withCursor (base : Nat) (r : Runtime) (tm id v : Nat) :=
  (withDuration base r tm id v).pushScope.declareLocal cursor (.word (cursorAt r.state base))
def integralRef (base : Nat) (r : Runtime) (tm id v : Nat) :=
  (withCursor base r tm id v).pushScope.declareLocal a0 (MainExpiry.scheduleRef base)
def integralTime (base : Nat) (r : Runtime) (tm id v : Nat) := (integralRef base r tm id v).declareLocal a1 (.word tm)
def integralId (base : Nat) (r : Runtime) (tm id v : Nat) := (integralTime base r tm id v).declareLocal a2 (.word id)
def integralResult (base : Nat) (r : Runtime) (tm id v result : Nat) := (integralId base r tm id v).declareLocal ie (.word result)
macro "amount_write" : tactic => `(tactic|
  simp [integralResult,integralId,integralTime,integralRef,withCursor,withDuration,outputFrame,
    marked,entered,withRef,temp,root,frame,tmp,a0,a1,a2,er,ie,out0,dur,cursor,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainPreview
