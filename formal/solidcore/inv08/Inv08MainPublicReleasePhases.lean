import Inv08MainPublicReleaseStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

def start (r : Runtime) (tm : Nat) := (root r tm 0).pushScope
def resolutionNamed (r : Runtime) (tm amount : Nat) := (start r tm).declareLocal first (.word amount)
def resolutionDone (r : Runtime) (tm : Nat) :=
  resolutionNamed {r with state:=afterResolution r.state tm} tm (payout r.state 5 tm)
def savedResolution (r : Runtime) (tm : Nat) :=
  (resolutionDone r tm).declareLocal saved (.word (payout r.state 5 tm))
def purchaseNamed (r : Runtime) (tm amount : Nat) := (savedResolution r tm).declareLocal second (.word amount)
def purchaseDone (r : Runtime) (tm : Nat) :=
  {purchaseNamed r tm (payout (afterResolution r.state tm) 1 tm) with state:=afterPurchase r.state tm}

def output (r : Runtime) (tm amount : Nat) :=
  {(((root r tm amount).pushScope.declareLocal first (.word (payout r.state 5 tm))).declareLocal
    saved (.word (payout r.state 5 tm))).declareLocal second
      (.word (payout (afterResolution r.state tm) 1 tm)) with state:=afterPurchase r.state tm}
def finished (r : Runtime) (tm : Nat) := {output r tm (value r.state tm) with state:=finalState r.state tm}

def completed (r : Runtime) (tm : Nat) :=
  ({r with state:=finalState r.state tm}.withFrame (frame tm (value r.state tm))).pushScope.pushScope.pushScope

theorem finishedPop (r : Runtime) (tm : Nat) : (finished r tm).popScope=completed r tm := by
  simp only [finished,output,completed,root,entry,Runtime.withFrame,Runtime.pushScope,Runtime.popScope,
    Runtime.declareLocal,LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

macro "public_release_phase_write" : tactic => `(tactic|
  simp [finished,output,purchaseDone,purchaseNamed,savedResolution,resolutionDone,resolutionNamed,start,
    afterResolution,afterPurchase,MainRelease.afterCall,result,args,aliased,root,entry,frame,a0,a1,rr,first,second,saved,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

set_option maxHeartbeats 1200000 in
theorem resolutionPhase (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (h : MainRelease.Ready r.state 5 tm) :
    Stmt.eval (n+71) model.core.table c (resolutionNamed r tm 0) (phase first 1).value=
      pure (.normal (resolutionDone r tm)) := by
  let t := model.core.table
  let begin := resolutionNamed r tm 0
  let pre := result begin 5 tm 0
  let paid := payout r.state 5 tm
  let state := afterResolution r.state tm
  let quoted := result (resolutionNamed {r with state:=state} tm 0) 5 tm paid
  let finish := result (resolutionNamed {r with state:=state} tm paid) 5 tm paid
  have B := MainPublicPreview.aliasEval (n+69) t c begin.pushScope 1 fields (by decide)
  change Stmt.eval _ t c begin.pushScope (MainPublicPreview.aliasSchedule 1).value=
    pure (.normal (aliased begin 5)) at B
  have T := Inv32Hoist.declEval (n+69) t c (aliased begin 5) a1 .uint256 _ tm
    (MainExpiry.local48 c _ "until" tm h.preview.time rfl _ (Nat.le_succ _)) rfl
  have Z := Inv32FloorStart.zero (n+69) t c (args begin 5 tm) rr
  have C := MainRelease.call n c pre 5 tm a0 a1 [rr] rfl rfl fields h
  have store : internalCallAssign (MainRelease.afterCall pre 5 tm) [rr] [.word (payout pre.state 5 tm)]=
      pure (.normal quoted) := by
    dsimp only [pre,quoted,begin,state,paid]
    public_release_phase_write
  have cap := Inv32Internal.capture _ _ _ _ _ [rr] _ (C.trans store)
  have P := Inv32Temps.copy (n+69) t c quoted finish first rr 0 paid rfl rfl
    (by dsimp only [quoted,finish,begin,state,paid];public_release_phase_write)
  exact Inv32Hoist.block _ _ _ _ finish _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ T).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans
    (by rw [Stmt.evalList]))))))

def purchaseAt (r : Runtime) (tm prior amount : Nat) :=
  (((start r tm).declareLocal first (.word prior)).declareLocal saved (.word prior)).declareLocal second (.word amount)
def purchaseEndAt (r : Runtime) (tm prior : Nat) :=
  {purchaseAt r tm prior (payout r.state 1 tm) with
    state:=MainRelease.releaseState r.state 1 (payout r.state 1 tm) (q r.state 1 tm)}
macro "purchase_at_write" : tactic => `(tactic|
  simp [purchaseEndAt,purchaseAt,start,MainRelease.afterCall,result,args,aliased,root,entry,frame,
    a0,a1,rr,first,second,saved,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

set_option maxHeartbeats 1200000 in
theorem purchasePhaseAt (n : Nat) (c : Context) (r : Runtime) (tm prior : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (h : MainRelease.Ready r.state 1 tm) :
    Stmt.eval (n+71) model.core.table c (purchaseAt r tm prior 0) (phase second 0).value=
      pure (.normal (purchaseEndAt r tm prior)) := by
  let t := model.core.table
  let begin := purchaseAt r tm prior 0
  let pre := result begin 1 tm 0
  let paid := payout r.state 1 tm
  let state := MainRelease.releaseState r.state 1 paid (q r.state 1 tm)
  let quoted := {result begin 1 tm paid with state:=state}
  let finish := {result (purchaseAt r tm prior paid) 1 tm paid with state:=state}
  have B := MainPublicPreview.aliasEval (n+69) t c begin.pushScope 0 fields (by decide)
  change Stmt.eval _ t c begin.pushScope (MainPublicPreview.aliasSchedule 0).value=
    pure (.normal (aliased begin 1)) at B
  have T := Inv32Hoist.declEval (n+69) t c (aliased begin 1) a1 .uint256 _ tm
    (MainExpiry.local48 c _ "until" tm h.preview.time rfl _ (Nat.le_succ _)) rfl
  have Z := Inv32FloorStart.zero (n+69) t c (args begin 1 tm) rr
  have C := MainRelease.call n c pre 1 tm a0 a1 [rr] rfl rfl fields h
  have store : internalCallAssign (MainRelease.afterCall pre 1 tm) [rr] [.word (payout pre.state 1 tm)]=
      pure (.normal quoted) := by
    dsimp only [pre,quoted,begin,state,paid]
    purchase_at_write
  have cap := Inv32Internal.capture _ _ _ _ _ [rr] _ (C.trans store)
  have P := Inv32Temps.copy (n+69) t c quoted finish second rr 0 paid rfl rfl
    (by dsimp only [quoted,finish,begin,state,paid];purchase_at_write)
  exact Inv32Hoist.block _ _ _ _ finish _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ T).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans
    (by rw [Stmt.evalList]))))))

theorem purchasePhase (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (h : MainRelease.Ready (afterResolution r.state tm) 1 tm) :
    Stmt.eval (n+71) model.core.table c (purchaseNamed r tm 0) (phase second 0).value=
      pure (.normal (purchaseDone r tm)) := by
  exact purchasePhaseAt n c {r with state:=afterResolution r.state tm} tm (payout r.state 5 tm) fields h

end Inv08.MainPublicRelease
