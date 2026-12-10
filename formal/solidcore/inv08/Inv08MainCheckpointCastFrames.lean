import Inv08MainCheckpointFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

def hoisted (r : Runtime) (amount : Nat) := (advanceRoot r).declareLocal hoist (.word amount)
def castArg (r : Runtime) (tm amount : Nat) := (hoisted r amount).pushScope.declareLocal a0 (.word tm)
def castResult (r : Runtime) (tm amount returned : Nat) := (castArg r tm amount).declareLocal castRet (.word returned)
def atView (r : Runtime) (tm : Nat) := (hoisted r tm).declareLocal viewed (.word tm)
def atRelease (r : Runtime) (tm amount : Nat) := (atView r tm).declareLocal hoist (.word amount)
def releaseArg (r : Runtime) (tm amount : Nat) := (atRelease r tm amount).pushScope.declareLocal a0 (.word tm)
def releaseResult (r : Runtime) (tm amount returned : Nat) := (releaseArg r tm amount).declareLocal releaseRet (.word returned)

theorem releaseResultPop (r : Runtime) (tm amount returned : Nat) :
    (releaseResult r tm amount returned).popScope=atRelease r tm amount := by
  simp only [releaseResult,releaseArg,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,
    LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

theorem advancedPop (r : Runtime) (tm amount : Nat) :
    (atRelease r tm amount).popScope=branchRoot r 0 := by
  simp only [atRelease,atView,hoisted,advanceRoot,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,
    LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

macro "checkpoint_cast_write" : tactic => `(tactic|
  simp [releaseResult,releaseArg,atRelease,atView,castResult,castArg,hoisted,advanceRoot,branchRoot,root,entry,frame,
    hoist,viewed,a0,castRet,releaseRet,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainCheckpoint
