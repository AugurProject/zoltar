import Uni04Leaf
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04

def frame (parent outcome : Nat) : Frame :=
  [("universeId",.word parent),("outcomeIndex",.word outcome),("_ret0",.word 0)]
def entry (r : Runtime) (parent outcome : Nat) := r.withFrame (frame parent outcome)
def outer (r : Runtime) (parent outcome : Nat) := (entry r parent outcome).pushScope
def inner (r : Runtime) (parent outcome : Nat) := (outer r parent outcome).pushScope
def leaf (r : Runtime) (parent outcome : Nat) := (inner r parent outcome).pushScope
def loaded (r : Runtime) (parent outcome : Nat) :=
  (leaf r parent outcome).declareLocal digest (.fixedBytes 32 (hashWord parent outcome))

theorem scopePop (r : Runtime) : r.pushScope.popScope=r := by
  simp only [Runtime.pushScope,Runtime.popScope,List.drop_succ_cons,List.drop_zero]

theorem loadedPop (r : Runtime) (parent outcome : Nat) : (loaded r parent outcome).popScope=inner r parent outcome := by
  simp only [loaded,leaf,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,LocalEnv.declare,
    List.drop_succ_cons,List.drop_zero]

theorem outerParent (r : Runtime) (parent outcome : Nat) :
    (outer r parent outcome).lookupLocal? "universeId"=some (.word parent) := by
  simp [outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

theorem outerOutcome (r : Runtime) (parent outcome : Nat) :
    (outer r parent outcome).lookupLocal? "outcomeIndex"=some (.word outcome) := by
  simp [outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

theorem leafParent (r : Runtime) (parent outcome : Nat) :
    (leaf r parent outcome).lookupLocal? "universeId"=some (.word parent) := by
  simp [leaf,inner,outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

theorem leafOutcome (r : Runtime) (parent outcome : Nat) :
    (leaf r parent outcome).lookupLocal? "outcomeIndex"=some (.word outcome) := by
  simp [leaf,inner,outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?]

theorem loadedDigest (r : Runtime) (parent outcome : Nat) :
    (loaded r parent outcome).lookupLocal? digest=some (.fixedBytes 32 (hashWord parent outcome)) := by
  simp [loaded,leaf,Runtime.declareLocal,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?]

theorem writeParent (r : Runtime) (parent outcome : Nat) :
    (outer r parent outcome).assignLocal? "universeId" (.word parent)=some (outer r parent outcome) := by
  simp [outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.assignLocal?,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,LocalEnv.assign?,Frame.assign?,Source.Value.coerceLike?]

theorem writeOutcome (r : Runtime) (parent outcome : Nat) :
    (outer r parent outcome).assignLocal? "outcomeIndex" (.word outcome)=some (outer r parent outcome) := by
  simp [outer,entry,frame,Runtime.withFrame,Runtime.pushScope,Runtime.assignLocal?,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?,LocalEnv.assign?,Frame.assign?,Source.Value.coerceLike?]

end Uni04
