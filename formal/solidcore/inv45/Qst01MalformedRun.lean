import Qst01MalformedShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MalformedPublic
open Public

def entry (r : Runtime) (q answer malformed : Nat) := r.withFrame [
  ("questionId",.word q),("answer",.word answer),("malformed",.word malformed)]
def callFrame (r : Runtime) (q answer malformed invalid second : Nat) := r.withFrame [
  ("_ret__classifyScalarAnswer_2",.word second),("_ret__classifyScalarAnswer_1",.word invalid),
  ("_ret__classifyScalarAnswer_0",.word malformed),("_ic_arg_1",.word answer),("_ic_arg_0",.word q)]
private theorem defaultDecl (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (fuel+1) t c r (MainPublic.boolDecl name).value=pure (.normal (r.declareLocal name (.word 0))) := by
  change Stmt.eval _ _ _ _ (.varDecl .bool name none)=_
  rw [Stmt.eval]
  dsimp only
  rw [Ty.defaultValue]

/-- The complete generated public body, parameterized only by the actual private
call's execution. The public specializations discharge this premise. -/
theorem execution (fuel : Nat) (c : Context) (r : Runtime) (q answer malformed invalid second : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields)
    (scalar : r.state.loadSlot (labelsSlot q)=0)
    (callee : ∀ (n : Nat) (rt : Runtime), rt.state=r.state →
      rt.lookupLocal? "_ic_arg_0"=some (.word q) → rt.lookupLocal? "_ic_arg_1"=some (.word answer) →
      Stmt.eval (n+6) model.core.table c rt
        (.internalCall MainPublic.classifyTargets MainClassifier.key [.var "_ic_arg_0",.var "_ic_arg_1"])=
        internalCallAssign rt MainPublic.classifyTargets [.word malformed,.word invalid,.word second]) :
    Stmt.eval (fuel+12) model.core.table c (entry r q answer 0) fn.body=
      pure (.normal (entry r q answer malformed)) := by
  let t := model.core.table
  let start := entry r q answer 0
  let final := entry r q answer malformed
  let base := start.pushScope.pushScope
  let counted := base.declareLocal "labelCount" (.word 0)
  let doneCounted := final.pushScope.pushScope.declareLocal "labelCount" (.word 0)
  let inner := counted.pushScope
  let p := inner.declareLocal "_ic_arg_0" (.word q)
  let b := p.declareLocal "_ic_arg_1" (.word answer)
  let f := b.declareLocal "_ret__classifyScalarAnswer_0" (.word 0)
  let g := f.declareLocal "_ret__classifyScalarAnswer_1" (.word 0)
  let init := g.declareLocal "_ret__classifyScalarAnswer_2" (.word 0)
  let captured := callFrame counted q answer malformed invalid second
  let done := callFrame doneCounted q answer malformed invalid second
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+10) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+10) t c start.pushScope "answer" answer A rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have count := Public.lengthReads c base q fields rfl
  have zero : base.state.loadSlot (labelsSlot q)=0 := scalar
  rw [zero] at count
  have readCount : Inv40.Reads c base MainPublic.labelCountP.value 0 := Inv08.ReleaseQuote.readClean count (by decide)
  have declareCount := Add.declareWord (fuel+9) t "labelCount" readCount
  have cond : Inv40.Reads c counted (Scalar.neZero (wvar "labelCount")).value 0 :=
    Scalar.nonzero (MulDiv.wordVar c counted "labelCount" 0 (by decide) rfl) (by decide)
  have skipCat : Stmt.eval (fuel+10) t c counted
      (Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip).value=pure (.normal counted) := by
    have no := MulDiv.branchFalse (fuel+9) t c counted categorical Stmt_skip _ cond
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have dp := Add.declareWord (fuel+8) t "_ic_arg_0" (MulDiv.wordVar c inner "questionId" q Q rfl)
  have db := Add.declareWord (fuel+8) t "_ic_arg_1" (MulDiv.wordVar c p "answer" answer A rfl)
  have df := defaultDecl (fuel+8) t c b "_ret__classifyScalarAnswer_0"
  have dg := defaultDecl (fuel+8) t c f "_ret__classifyScalarAnswer_1"
  have dz := Inv32FloorStart.zero (fuel+8) t c g "_ret__classifyScalarAnswer_2"
  have called := callee (fuel+2) init rfl rfl rfl
  have assigned : internalCallAssign init MainPublic.classifyTargets [.word malformed,.word invalid,.word second]=
      pure (.normal captured) := by
    simp [internalCallAssign,MainPublic.classifyTargets,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
      init,g,f,b,p,inner,captured,callFrame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,
      Runtime.pushScope,Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have capture : Stmt.eval (fuel+9) t c init MainPublic.classifierCall.value=pure (.normal captured) :=
    Inv32Internal.capture _ _ _ _ _ MainPublic.classifyTargets _ (called.trans assigned)
  have copy := Inv32Temps.copy (fuel+8) t c captured done "malformed" "_ret__classifyScalarAnswer_0" 0 malformed rfl rfl
    (by simp [captured,done,callFrame,counted,doneCounted,base,start,final,entry,Runtime.assignLocal?,
      Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,Runtime.declareLocal,LocalEnv.declare,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have classRun : Stmt.evalList (fuel+9) t c inner (classifySteps.map Pattern.value)=pure (.normal done) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dp).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ db).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ df).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dg).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dz).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ capture).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copy).trans
    change Stmt.evalList _ _ _ _ []=_
    rw [Stmt.evalList.eq_def]
  have classBlock : Stmt.eval (fuel+10) t c counted (block classifySteps).value=pure (.normal doneCounted) := by
    rw [show (block classifySteps).value=Source.Stmt.block (classifySteps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [classRun]
    rfl
  have run : Stmt.evalList (fuel+10) t c base (steps.map Pattern.value)=pure (.normal doneCounted) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareCount).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipCat).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ classBlock).trans
    change Stmt.evalList _ _ _ _ []=_
    rw [Stmt.evalList.eq_def]
  have innerBlock : Stmt.eval (fuel+11) t c start.pushScope (block steps).value=pure (.normal final.pushScope) := by
    rw [show (block steps).value=Source.Stmt.block (steps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [run]
    rfl
  have skip : Stmt.eval (fuel+11) t c start.pushScope Stmt_skip.value=pure (.normal start.pushScope) := by
    change Stmt.eval _ _ _ _ .skip=_
    rw [Stmt.eval]
  have cq : Stmt.eval (fuel+11) t c start.pushScope (param "questionId").value=pure (.normal start.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+11) t c start.pushScope (param "answer").value=pure (.normal start.pushScope) := cleanA
  rw [source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_])=_
  rw [Stmt.eval]
  dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ innerBlock,Stmt.evalList]
  rfl
#print axioms execution
end Inv45.MalformedPublic
