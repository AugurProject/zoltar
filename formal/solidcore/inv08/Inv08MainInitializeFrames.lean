import Inv08MainInitializeGuards
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainInitialize

abbrev hoist := MainCheckpoint.hoist
abbrev a0 := MainCheckpoint.a0
abbrev castRet := MainCheckpoint.castRet
abbrev clockWord := MainCheckpoint.clockWord

def frame (dp dr : Nat) : Frame := [("purchaseFeePeriod",.word dp),("resolutionFeePeriod",.word dr)]
def entry (r : Runtime) (dp dr : Nat) := r.withFrame (frame dp dr)
def root (r : Runtime) (dp dr : Nat) := (entry r dp dr).pushScope.pushScope.pushScope
def start (r : Runtime) (dp dr : Nat) := (root r dp dr).pushScope

def hoisted (r : Runtime) (amount : Nat) := r.declareLocal hoist (.word amount)
def castArg (r : Runtime) (tm amount : Nat) := (hoisted r amount).pushScope.declareLocal a0 (.word tm)
def castResult (r : Runtime) (tm amount returned : Nat) := (castArg r tm amount).declareLocal castRet (.word returned)
macro "initialize_cast_write" : tactic => `(tactic|
  simp_all [castResult,castArg,hoisted,hoist,a0,castRet,MainCheckpoint.hoist,MainCheckpoint.a0,MainCheckpoint.castRet,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainInitialize
