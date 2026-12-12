import Inv08MainInitializeClock
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainInitialize

def purchaseDone (r : Runtime) (dp dr : Nat) :=
  {start r dp dr with state:=durationState r.state 1 dp}
def durationsDone (r : Runtime) (dp dr : Nat) :=
  {purchaseDone r dp dr with state:=durationState (durationState r.state 1 dp) 5 dr}
def castDone (r : Runtime) (dp dr tm : Nat) := hoisted (durationsDone r dp dr) tm
def finished (r : Runtime) (dp dr tm : Nat) :=
  {castDone r dp dr tm with state:=initializedState r.state dp dr tm}

theorem finishedPop (r : Runtime) (dp dr tm : Nat) :
    (finished r dp dr tm).popScope=root {r with state:=initializedState r.state dp dr tm} dp dr := by
  simp only [finished,castDone,durationsDone,purchaseDone,hoisted,start,root,entry,Runtime.withFrame,
    Runtime.declareLocal,Runtime.pushScope,Runtime.popScope,LocalEnv.declare,List.drop_succ_cons,List.drop_zero]

theorem runSteps (n : Nat) (c : Context) (r : Runtime) (dp dr : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (fresh : MainPreview.durationAt r.state 1=0) (pf : dp<2^48) (rf : dr<2^48)
    (pp : 0<dp) (rp : 0<dr) (tf : clockWord c<2^48) :
    Stmt.eval (n+58) model.core.table c (root r dp dr) (block steps).value=
      pure (.normal (root {r with state:=initializedState r.state dp dr (clockWord c)} dp dr)) := by
  let t := model.core.table
  let tm := clockWord c
  have E := emptyGuard (n+55) c (start r dp dr) fields fresh
  have P := positiveGuard (n+56) c (start r dp dr) dp dr pf rf pp rp rfl rfl
  have W0 := durationWriteRuns (n+56) c (start r dp dr) 0 dp "purchaseFeePeriod" fields (by decide) pf rfl
  change Stmt.eval (n+57) t c (start r dp dr)
    (.assign (target 0).value (Expiry.w48 "purchaseFeePeriod").value)=pure (.normal (purchaseDone r dp dr)) at W0
  have W1 := durationWriteRuns (n+56) c (purchaseDone r dp dr) 1 dr "resolutionFeePeriod" fields (by decide) rf rfl
  change Stmt.eval (n+57) t c (purchaseDone r dp dr)
    (.assign (target 1).value (Expiry.w48 "resolutionFeePeriod").value)=pure (.normal (durationsDone r dp dr)) at W1
  have Z := Inv32FloorStart.zero (n+56) t c (durationsDone r dp dr) hoist
  have C := castBlock (n+51) c (durationsDone r dp dr) tf
  have T := clockWrite (n+56) c (castDone r dp dr tm) tm fields rfl tf
  change Stmt.eval (n+57) t c (castDone r dp dr tm) setClock.value=pure (.normal (finished r dp dr tm)) at T
  have nilStep : Stmt.evalList (n+57) t c (finished r dp dr tm) []=pure (.normal (finished r dp dr tm)) := by
    rw [Stmt.evalList]
  have sequence : Stmt.evalList (n+57) t c (start r dp dr)
      (steps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value))=pure (.normal (finished r dp dr tm)) :=
    (Inv32FloorStart.seqStep _ _ _ _ _ _ _ E).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ W0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ W1).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] T).trans nilStep))))))
  have blockRun := Inv32Hoist.block (n+57) t c (root r dp dr) (finished r dp dr tm) _ sequence
  exact blockRun.trans (congrArg (fun rt => (pure (.normal rt) : SolI Result)) (finishedPop r dp dr tm))

end Inv08.MainInitialize
