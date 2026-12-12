import Qst01MalformedCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MalformedPublic
open Public

theorem categoricalExecution (fuel : Nat) (c : Context) (r : Runtime) (q answer labels : Nat)
    (Q : q<R) (A : answer<R) (L : labels<R) (positive : labels≠0)
    (fields : c.storageFields=model.core.storageFields)
    (stored : r.state.loadSlot (labelsSlot q)=labels) :
    Stmt.eval (fuel+5) model.core.table c (entry r q answer 0) fn.body=
      pure (.returned (entry r q answer 0) [.word (if labels<answer then 1 else 0)]) := by
  let t := model.core.table
  let start := entry r q answer 0
  let s := start.pushScope.pushScope
  let v := s.declareLocal "labelCount" (.word labels)
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "answer" answer A rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have count := Public.lengthReads c s q fields rfl
  have saved : s.state.loadSlot (labelsSlot q)=labels := stored
  rw [saved] at count
  have readCount : Inv40.Reads c s MainPublic.labelCountP.value labels := Inv08.ReleaseQuote.readClean count L
  have declareCount := Add.declareWord (fuel+2) t "labelCount" readCount
  have cond : Inv40.Reads c v (Scalar.neZero (wvar "labelCount")).value 1 := by
    simpa only [ite_eq_right positive] using
      Scalar.nonzero (MulDiv.wordVar c v "labelCount" labels L rfl) L
  have gt := Inv08.ReleaseQuote.binary (MulDiv.wordVar c v "answer" answer A rfl)
    (MulDiv.wordVar c v "labelCount" labels L rfl) .gt (by intro h;cases h) (by intro h;cases h)
    (by cases c.checked <;> exact Inv32WideGuards.gtWord answer labels A L)
  have expr : Expr.eval c v (Expr_binary BinaryOp_gt (wvar "answer") (wvar "labelCount")).value=
      pure (.word (if labels<answer then 1 else 0),v) := by
    change Expr.evalFuel (_+1) c v _=_
    exact gt _ (Nat.le_succ _)
  have values : Expr.evalReturnList c v [(Expr_binary BinaryOp_gt (wvar "answer") (wvar "labelCount")).value]=
      pure ([.word (if labels<answer then 1 else 0)],v) := by
    change (do let (x,z) ← Expr.eval c v (Expr_binary BinaryOp_gt (wvar "answer") (wvar "labelCount")).value
               pure ([x],z))=_
    rw [expr]
    rfl
  have ret : Stmt.eval (fuel+2) t c v categorical.value=
      pure (.returned v [.word (if labels<answer then 1 else 0)]) := by
    change Stmt.eval _ _ _ _ (.returnValues [_])=_
    rw [Stmt.eval]
    dsimp only
    rw [values]
    rfl
  have branch : Stmt.eval (fuel+3) t c v
      (Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip).value=
        pure (.returned v [.word (if labels<answer then 1 else 0)]) := by
    change Stmt.eval _ _ _ _ (.ifElse _ _ .skip)=_
    rw [Inv32Blocks.branch (fuel+2) t c v _ _ _ true
      (show Expr.eval c v (Scalar.neZero (wvar "labelCount")).value=pure (.word 1,v) from cond _ (Nat.le_succ _))]
    exact ret
  have run : Stmt.evalList (fuel+3) t c s (steps.map Pattern.value)=
      pure (.returned v [.word (if labels<answer then 1 else 0)]) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareCount).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ branch
  have inner : Stmt.eval (fuel+4) t c start.pushScope (block steps).value=
      pure (.returned start.pushScope [.word (if labels<answer then 1 else 0)]) := by
    rw [show (block steps).value=Source.Stmt.block (steps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [run]
    rfl
  have skip : Stmt.eval (fuel+4) t c start.pushScope Stmt_skip.value=pure (.normal start.pushScope) := by
    change Stmt.eval _ _ _ _ .skip=_
    rw [Stmt.eval]
  have cq : Stmt.eval (fuel+4) t c start.pushScope (param "questionId").value=pure (.normal start.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+4) t c start.pushScope (param "answer").value=pure (.normal start.pushScope) := cleanA
  rw [source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_])=_
  rw [Stmt.eval]
  dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip]
  rw [Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inner]
  rfl
#print axioms categoricalExecution
end Inv45.MalformedPublic
