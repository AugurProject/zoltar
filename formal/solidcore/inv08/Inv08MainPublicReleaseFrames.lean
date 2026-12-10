import Inv08MainPublicReleaseShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicRelease

def frame (tm amount : Nat) : Frame := [("until",.word tm),("ethAmount",.word amount)]
def entry (r : Runtime) (tm amount : Nat) := r.withFrame (frame tm amount)
def root (r : Runtime) (tm amount : Nat) := (entry r tm amount).pushScope.pushScope.pushScope

def aliased (r : Runtime) (base : Nat) := r.pushScope.declareLocal a0 (MainExpiry.scheduleRef base)
def args (r : Runtime) (base tm : Nat) := (aliased r base).declareLocal a1 (.word tm)
def result (r : Runtime) (base tm amount : Nat) := (args r base tm).declareLocal rr (.word amount)

macro "public_release_write" : tactic => `(tactic|
  simp [result,args,aliased,root,entry,frame,a0,a1,rr,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainPublicRelease
