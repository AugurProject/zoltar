import Inv08MainPublicPreviewBindings
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview

def name (second : Bool) := if second then "resolution" else "purchase"
def index (second : Bool) : Nat := if second then 1 else 0
def base (second : Bool) : Nat := if second then 5 else 1

theorem slot (second : Bool) : memberSlot 1 (index second*4)=base second := by cases second <;> decide
theorem readyAt (h : Ready state tm) (second : Bool) : MainPreview.Ready state (base second) tm := by
  cases second with
  | false => exact h.purchase
  | true => exact h.resolution

def frame (tm : Nat) : Frame := [("until",.word tm),("ethAmount",.word 0)]
def root (r : Runtime) (tm : Nat) := (r.withFrame (frame tm)).pushScope.pushScope
def named (r : Runtime) (second : Bool) (amount : Nat) := r.declareLocal (name second) (.word amount)
def referenced (r : Runtime) (second : Bool) (amount : Nat) := (named r second amount).declareLocal a0 (scheduleRef (base second))
def timed (r : Runtime) (second : Bool) (tm amount : Nat) := (referenced r second amount).declareLocal a1 (.word tm)
def ret0 (r : Runtime) (second : Bool) (tm amount quote : Nat) := (timed r second tm amount).declareLocal p0 (.word quote)
def results (r : Runtime) (second : Bool) (tm amount quote id : Nat) := (ret0 r second tm amount quote).declareLocal p1 (.word id)
def begin (r : Runtime) (tm : Nat) (second : Bool) := if second then
  results (root r tm) false tm (payout r.state 1 tm) (payout r.state 1 tm) (q r.state 1 tm) else root r tm

def phaseAmount (r : Runtime) (tm : Nat) (second : Bool) := payout r.state (base second) tm
def phaseId (r : Runtime) (tm : Nat) (second : Bool) := q r.state (base second) tm
macro "public_preview_write" : tactic => `(tactic|
  simp [results,ret0,timed,referenced,named,begin,root,frame,name,index,base,a0,a1,p0,p1,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

end Inv08.MainPublicPreview
