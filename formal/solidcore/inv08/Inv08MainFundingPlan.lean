import Inv08MainFundingTuple
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

def endTime (state : State) (kind : Nat) := throughAt state+durationAt state (base kind)
def countedState (state : State) (kind amount : Nat) (previous : Record) :=
  afterCount (outstandingState state (base kind) amount) (base kind) (endTime state kind) previous
def writtenState (state : State) (kind amount : Nat) (previous : Record) :=
  install (countedState state kind amount previous)
    (recordSlot (base kind) (latestAt (countedState state kind amount previous) (base kind)))
    (addedRecord previous amount (endTime state kind))
def finalState (state : State) (kind amount : Nat) (previous : Record) :=
  cursorState (writtenState state kind amount previous) (base kind) amount

structure Ready (state : State) (kind amount : Nat) (previous : Record) : Prop where
  endFit : endTime state kind<2^48
  nonzero : 0<amount
  cap : MainRelease.outstandingAt state (base kind)+amount<2^128
  seen : priorRecord (outstandingState state (base kind) amount) (base kind)
    (latestAt (outstandingState state (base kind) amount) (base kind))=previous
  nextFit : previous.ending≠endTime state kind →
    latestAt (outstandingState state (base kind) amount) (base kind)+1<2^48
  rateFit : previous.rate+amount<R
  weightFit : previous.weight+amount*endTime state kind<R
  cursorFit : cursorAt (writtenState state kind amount previous) (base kind)+
    amount*throughAt (writtenState state kind amount previous)<R

theorem Ready.amountWord {state : State} {kind amount : Nat} {previous : Record} (h : Ready state kind amount previous) : amount<R := by
  have bound : MainRelease.outstandingAt state (base kind)+amount<R := lt_trans h.cap (by decide)
  exact lt_of_le_of_lt (Nat.le_add_left _ _) bound

theorem Ready.sumWord {state : State} {kind amount : Nat} {previous : Record} (h : Ready state kind amount previous) :
    MainRelease.outstandingAt state (base kind)+amount<R := lt_trans h.cap (by decide)

def frame (kind amount : Nat) : Frame := [("kind",.word kind),("ethAmount",.word amount)]
def entry (r : Runtime) (kind amount : Nat) := r.withFrame (frame kind amount)
def root (r : Runtime) (kind amount : Nat) := (entry r kind amount).pushScope.pushScope.pushScope
def unaliased (r : Runtime) (kind amount : Nat) := (root r kind amount).pushScope
def start (r : Runtime) (kind amount : Nat) := (unaliased r kind amount).declareLocal "schedule" (scheduleRef (base kind))
def funded (r : Runtime) (kind amount : Nat) := {start r kind amount with state:=outstandingState r.state (base kind) amount}
def atEnd (r : Runtime) (kind amount : Nat) := (funded r kind amount).declareLocal "end" (.word (endTime r.state kind))
def withPrevious (r : Runtime) (kind amount : Nat) (previous : Record) := snapshot (atEnd r kind amount) previous
def counted (r : Runtime) (kind amount : Nat) (previous : Record) :=
  {withPrevious r kind amount previous with state:=countedState r.state kind amount previous}
def written (r : Runtime) (kind amount : Nat) (previous : Record) :=
  {counted r kind amount previous with state:=writtenState r.state kind amount previous}
def finished (r : Runtime) (kind amount : Nat) (previous : Record) :=
  {written r kind amount previous with state:=finalState r.state kind amount previous}
def post (r : Runtime) (kind amount : Nat) (previous : Record) :=
  {allocated r previous with state:=finalState r.state kind amount previous}

theorem finishedPop (r : Runtime) (kind amount : Nat) (previous : Record) :
    (finished r kind amount previous).popScope=root (post r kind amount previous) kind amount := by
  simp only [finished,written,counted,withPrevious,atEnd,funded,start,unaliased,post,snapshot,allocated,
    root,entry,Runtime.withFrame,Runtime.allocMemory,Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,
    LocalEnv.declare,List.drop_succ_cons,List.drop_zero]
  rfl

end Inv08.MainFunding
