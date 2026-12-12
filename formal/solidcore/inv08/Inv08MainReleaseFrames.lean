import Inv08MainReleaseRecord
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

def frame (base tm amount : Nat) : Frame := [("schedule",scheduleRef base),("until",.word tm),("ethAmount",.word amount)]
def root (base : Nat) (r : Runtime) (tm amount : Nat) := (r.withFrame (frame base tm amount)).pushScope.pushScope
def withId (base : Nat) (r : Runtime) (tm amount id : Nat) := (root base r tm amount).declareLocal "expiredId" (.word id)
def withRef (base : Nat) (r : Runtime) (tm amount id : Nat) := (withId base r tm amount id).pushScope.declareLocal a0 (scheduleRef base)
def entered (base : Nat) (r : Runtime) (tm amount id : Nat) := (withRef base r tm amount id).declareLocal a1 (.word tm)
def result0 (base : Nat) (r : Runtime) (tm amount id quote : Nat) := (entered base r tm amount id).declareLocal p0 (.word quote)
def results (base : Nat) (r : Runtime) (tm amount id quote selected : Nat) := (result0 base r tm amount id quote).declareLocal p1 (.word selected)
macro "release_write" : tactic => `(tactic|
  simp [results,result0,entered,withRef,withId,root,frame,a0,a1,p0,p1,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainRelease
