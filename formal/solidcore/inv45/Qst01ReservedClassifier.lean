import Qst01ClassifierWords
import Inv45MainClassifierRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies Inv32FloorStart Inv32FloorFastPath
namespace Inv45.AllWordClassifier
open MainClassifier
/-- Reserved bits force the actual complete private classifier to return malformed
    before reading question storage. No tick-count or question-layout premise is needed. -/
theorem reservedExecution (fuel : Nat) (c : Context) (r : Runtime) (q a : Nat)
    (Q : q<R) (A : a<R) (bad : a &&& reservedMask≠0) :
    Stmt.eval (fuel+5) model.core.table c (entry r q a 0) fn.body=
      pure (.returned (entry r q a 0) [.word 1,.word 0,.word 0]) := by
  let t := model.core.table
  let start := entry r q a 0
  let inner := start.pushScope.pushScope
  have observed : reservedExpr.value.eval c inner=pure (.word 1,inner) := by
    have read := reservedWord c inner a A (by rfl)
    change Expr.evalFuel (reservedExpr.value.orderFuel+1) c inner reservedExpr.value=_
    simpa only [ite_eq_right bad] using read _ (Nat.le_succ _)
  have returned : Stmt.eval (fuel+2) t c inner (.returnValues [.word 1,.word 0,.word 0])=
      pure (.returned inner [.word 1,.word 0,.word 0]) := by
    rw [Stmt.eval]
    rfl
  have first : Stmt.eval (fuel+3) t c inner
      (.ifElse reservedExpr.value (.returnValues [.word 1,.word 0,.word 0]) .skip)=
      pure (.returned inner [.word 1,.word 0,.word 0]) := by
    rw [Inv32Blocks.branch (fuel+2) t c inner _ _ _ true observed]
    exact returned
  have stopped : Stmt.evalList (fuel+3) t c inner (steps.map Pattern.value)=
      pure (.returned inner [.word 1,.word 0,.word 0]) :=
    Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ first
  have inside : Stmt.eval (fuel+4) t c start.pushScope (block steps).value=
      pure (.returned start.pushScope [.word 1,.word 0,.word 0]) := by
    have done := blockReturned (fuel+3) t c start.pushScope inner (steps.map Pattern.value) _ stopped
    rw [show (block steps).value=Source.Stmt.block (steps.map Pattern.value) from rfl]
    simpa only [inner,Runtime.pushScope,Runtime.popScope,List.drop_succ_cons,List.drop_zero] using done
  have cleanQ := cleanParamExec (fuel+3) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := cleanParamExec (fuel+3) t c start.pushScope "answer" a A rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cq : Stmt.eval (fuel+4) t c start.pushScope (param "questionId").value=pure (.normal start.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+4) t c start.pushScope (param "answer").value=pure (.normal start.pushScope) := cleanA
  have skip : Stmt.eval (fuel+4) t c start.pushScope Stmt_skip.value=pure (.normal start.pushScope) := by
    change Stmt.eval _ _ _ _ .skip=_
    rw [Stmt.eval]
  rw [source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_,_,_])=_
  rw [Stmt.eval]
  dsimp only
  rw [seqStep _ _ _ _ _ _ _ cq,seqStep _ _ _ _ _ _ _ ca,
    seqStep _ _ _ _ _ _ _ skip,seqStep _ _ _ _ _ _ _ skip,seqStep _ _ _ _ _ _ _ skip]
  rw [Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inside]
  rfl
end Inv45.AllWordClassifier
