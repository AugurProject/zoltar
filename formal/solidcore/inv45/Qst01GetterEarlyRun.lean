import Qst01GetterEarlyClassify
import Inv45MainGetterRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.GetterEarly
open Public Bytes MainPublic
private theorem appendReturned (n : Nat) (t : FunctionTable) (c : Context)
    (head tail : List Source.Stmt) (r after : Runtime) (values : List Value)
    (run : Stmt.evalList n t c r head=pure (.returned after values)) :
    Stmt.evalList n t c r (head++tail)=pure (.returned after values) := by
  induction head generalizing r with
  | nil => rw [Stmt.evalList] at run; cases run
  | cons s rest ih =>
    simp only [List.cons_append,Stmt.evalList] at run ⊢
    cases h : Stmt.eval n t c r s with
    | done out =>
      cases out with
      | error e => rw [h] at run; cases run
      | ok v =>
        rw [h] at run
        cases v <;> first | exact ih _ run | exact run
    | request _ _ => rw [h] at run; cases run

theorem execution (fuel : Nat) (c : Context) (r : Runtime) (q answer outM outI outS : Nat)
    (Q : q<R) (A : answer<R) (early : outM=1 ∨ (outM=0 ∧ outI=1))
    (fields : c.storageFields=model.core.storageFields)
    (scalar : r.state.loadSlot (labelsSlot q)=0)
    (callee : ∀ (n : Nat) (rt : Runtime), rt.state=r.state →
      rt.lookupLocal? "_ic_arg_0"=some (.word q) → rt.lookupLocal? "_ic_arg_1"=some (.word answer) →
      Stmt.eval (n+6) model.core.table c rt
        (.internalCall classifyTargets MainClassifier.key [.var "_ic_arg_0",.var "_ic_arg_1"])=
        internalCallAssign rt classifyTargets [.word outM,.word outI,.word outS]) :
    ∃after, after.state=r.state ∧
      Stmt.eval (fuel+12) model.core.table c (entry r q answer (.bytes [])) getter.body=
        pure (.returned after [.bytes (earlyBytes outM)]) := by
  let t := model.core.table
  let initial := entry r q answer (.bytes [])
  let allocated := allocate r []
  let prepared := entry allocated q answer (.memoryRef r.nextMemory)
  let base := prepared.pushScope
  let s := base.pushScope
  let v := s.declareLocal "labelCount" (.word 0)
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+10) t c initial.pushScope "questionId" q Q rfl
    (by simp [initial,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+10) t c initial.pushScope "answer" answer A rfl
    (by simp [initial,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have loc : Stmt.eval (fuel+11) t c initial.pushScope Decimal.initRet.value=pure (.normal prepared.pushScope) := by
    change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "_ret0")=_
    rw [Stmt.eval];rfl
  have count := Public.lengthReads c s q fields rfl
  have zero : s.state.loadSlot (labelsSlot q)=0 := scalar
  rw [zero] at count
  have readCount : Inv40.Reads c s labelCountP.value 0 := Inv08.ReleaseQuote.readClean count (by decide)
  have declareCount := Add.declareWord (fuel+9) t "labelCount" readCount
  have cond : Inv40.Reads c v (Scalar.neZero (wvar "labelCount")).value 0 := by
    exact Scalar.nonzero (MulDiv.wordVar c v "labelCount" 0 (by decide) rfl) (by decide)
  have skipCat : Stmt.eval (fuel+10) t c v
      (Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip).value=pure (.normal v) := by
    have no := MulDiv.branchFalse (fuel+9) t c v categorical Stmt_skip _ cond
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have classify := classifyEarly (fuel+2) c base q answer outM outI outS Q A early rfl rfl callee
  let after := frame base q answer outM outI outS outM outI outS
  have rest : Stmt.evalList (fuel+10) t c v ((classifySteps++returnSteps).map Pattern.value)=
      pure (.returned after [.bytes (earlyBytes outM)]) := by
    rw [List.map_append]
    exact appendReturned _ _ _ _ _ _ _ _ classify
  have run : Stmt.evalList (fuel+10) t c s (steps.map Pattern.value)=
      pure (.returned after [.bytes (earlyBytes outM)]) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareCount).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipCat).trans
    exact rest
  have inner := Inv32FloorFastPath.blockReturned (fuel+10) t c prepared.pushScope after _ [.bytes (earlyBytes outM)] run
  refine ⟨after.popScope.popScope,rfl,?_⟩
  rw [source]
  apply Inv32FloorFastPath.blockReturned (fuel+11) t c initial after.popScope _
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ cleanQ).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ cleanA).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ loc).trans
  exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inner
#print axioms execution
end Inv45.GetterEarly
