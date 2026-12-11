import Uni04LibraryCall
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Uni04

abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
def waiting (r : Runtime) (parent outcome value : Nat) := (inner r parent outcome).declareLocal tmp (.word value)
def argsRoot (r : Runtime) (parent outcome value : Nat) := (waiting r parent outcome value).pushScope
def with0 (r : Runtime) (parent outcome value : Nat) := (argsRoot r parent outcome value).declareLocal a0 (.word parent)
def with1 (r : Runtime) (parent outcome value : Nat) := (with0 r parent outcome value).declareLocal a1 (.word outcome)
def callState (r : Runtime) (parent outcome value returned : Nat) := (with1 r parent outcome value).declareLocal retName (.word returned)

macro "getter_lookup" : tactic => `(tactic|
  simp [callState,with1,with0,argsRoot,waiting,inner,outer,entry,frame,a0,a1,tmp,retName,Runtime.withFrame,
    Runtime.declareLocal,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?])
macro "getter_write" : tactic => `(tactic|
  simp [callState,with1,with0,argsRoot,waiting,inner,outer,entry,frame,a0,a1,tmp,retName,Runtime.withFrame,
    Runtime.declareLocal,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,
    Runtime.assignLocal?,LocalEnv.assign?,Frame.assign?,Source.Value.coerceLike?])

theorem argsParent (r : Runtime) (parent outcome value : Nat) :
    (argsRoot r parent outcome value).lookupLocal? "universeId"=some (.word parent) := by getter_lookup

theorem argsOutcome (r : Runtime) (parent outcome value : Nat) :
    (with0 r parent outcome value).lookupLocal? "outcomeIndex"=some (.word outcome) := by getter_lookup

theorem callParent (r : Runtime) (parent outcome value returned : Nat) :
    (callState r parent outcome value returned).lookupLocal? a0=some (.word parent) := by getter_lookup

theorem callOutcome (r : Runtime) (parent outcome value returned : Nat) :
    (callState r parent outcome value returned).lookupLocal? a1=some (.word outcome) := by getter_lookup

theorem callReturn (r : Runtime) (parent outcome value returned : Nat) :
    (callState r parent outcome value returned).lookupLocal? retName=some (.word returned) := by getter_lookup

theorem callTmp (r : Runtime) (parent outcome value returned : Nat) :
    (callState r parent outcome value returned).lookupLocal? tmp=some (.word value) := by getter_lookup

theorem writeReturn (r : Runtime) (parent outcome value returned next : Nat) :
    (callState r parent outcome value returned).assignLocal? retName (.word next)=
      some (callState r parent outcome value next) := by getter_write

theorem writeTmp (r : Runtime) (parent outcome value returned next : Nat) :
    (callState r parent outcome value returned).assignLocal? tmp (.word next)=
      some (callState r parent outcome next returned) := by getter_write

theorem callPop (r : Runtime) (parent outcome value returned : Nat) :
    (callState r parent outcome value returned).popScope=waiting r parent outcome value := by
  simp only [callState,with1,with0,argsRoot,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,
    LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

theorem waitingPop (r : Runtime) (parent outcome value : Nat) :
    (waiting r parent outcome value).popScope=outer r parent outcome := by
  simp only [waiting,inner,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,
    LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

end Uni04
