import Qst01ClassifierDecoded
import Inv45MainGetterClassify
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.GetterEarly
open Public MainPublic
def frame (r : Runtime) (q a retM retI retS m i s : Nat) := r.withFrame [
  ("_ret__classifyScalarAnswer_2",.word retS),("_ret__classifyScalarAnswer_1",.word retI),
  ("_ret__classifyScalarAnswer_0",.word retM),("_ic_arg_1",.word a),("_ic_arg_0",.word q),
  ("secondPart",.word s),("invalid",.word i),("malformed",.word m),("labelCount",.word 0)]
def preparation := MainPublic.classifySteps.take 12
private theorem defaultDecl (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (fuel+1) t c r (boolDecl name).value=pure (.normal (r.declareLocal name (.word 0))) := by
  change Stmt.eval _ _ _ _ (.varDecl .bool name none)=_
  rw [Stmt.eval]
  dsimp only
  rw [Ty.defaultValue]

theorem prepare (fuel : Nat) (c : Context) (r : Runtime) (q a outM outI outS : Nat)
    (Q : q<R) (A : a<R)
    (questionHere : r.lookupLocal? "questionId"=some (.word q))
    (answerHere : r.lookupLocal? "answer"=some (.word a))
    (callee : ∀ (n : Nat) (rt : Runtime), rt.state=r.state →
      rt.lookupLocal? "_ic_arg_0"=some (.word q) → rt.lookupLocal? "_ic_arg_1"=some (.word a) →
      Stmt.eval (n+6) model.core.table c rt
        (.internalCall classifyTargets MainClassifier.key [.var "_ic_arg_0",.var "_ic_arg_1"])=
        internalCallAssign rt classifyTargets [.word outM,.word outI,.word outS]) :
    Stmt.evalList (fuel+8) model.core.table c (r.withFrame [("labelCount",.word 0)])
      (preparation.map Pattern.value)=pure (.normal (frame r q a outM outI outS outM outI outS)) := by
  let t := model.core.table
  let s := r.withFrame [("labelCount",.word 0)]
  let m := s.declareLocal "malformed" (.word 0)
  let i := m.declareLocal "invalid" (.word 0)
  let d := i.declareLocal "secondPart" (.word 0)
  let p := d.declareLocal "_ic_arg_0" (.word q)
  let b := p.declareLocal "_ic_arg_1" (.word a)
  let f := b.declareLocal "_ret__classifyScalarAnswer_0" (.word 0)
  let g := f.declareLocal "_ret__classifyScalarAnswer_1" (.word 0)
  let init := g.declareLocal "_ret__classifyScalarAnswer_2" (.word 0)
  let captured := frame r q a outM outI outS 0 0 0
  let copiedM := frame r q a outM outI outS outM 0 0
  let copiedI := frame r q a outM outI outS outM outI 0
  let done := frame r q a outM outI outS outM outI outS
  have qLook : d.lookupLocal? "questionId"=some (.word q) := by
    simpa [d,i,m,s,Runtime.declareLocal,Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using questionHere
  have aLook : p.lookupLocal? "answer"=some (.word a) := by
    simpa [p,d,i,m,s,Runtime.declareLocal,Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using answerHere
  have dm := defaultDecl (fuel+7) t c s "malformed"
  have di := defaultDecl (fuel+7) t c m "invalid"
  have dd := Inv32FloorStart.zero (fuel+7) t c i "secondPart"
  have dp := Add.declareWord (fuel+7) t "_ic_arg_0" (MulDiv.wordVar c d "questionId" q Q qLook)
  have db := Add.declareWord (fuel+7) t "_ic_arg_1" (MulDiv.wordVar c p "answer" a A aLook)
  have df := defaultDecl (fuel+7) t c b "_ret__classifyScalarAnswer_0"
  have dg := defaultDecl (fuel+7) t c f "_ret__classifyScalarAnswer_1"
  have dz := Inv32FloorStart.zero (fuel+7) t c g "_ret__classifyScalarAnswer_2"
  have ev := callee (fuel+1) init rfl rfl rfl
  have assigned : internalCallAssign init classifyTargets [.word outM,.word outI,.word outS]=pure (.normal captured) := by
    simp [internalCallAssign,classifyTargets,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,init,g,f,b,p,d,i,m,s,captured,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have called : Stmt.eval (fuel+8) t c init classifierCall.value=pure (.normal captured) :=
    Inv32Internal.capture _ _ _ _ _ classifyTargets _ (ev.trans assigned)
  have copyM := Inv32Temps.copy (fuel+7) t c captured copiedM "malformed" "_ret__classifyScalarAnswer_0" 0 outM rfl rfl
    (by simp [captured,copiedM,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyI := Inv32Temps.copy (fuel+7) t c copiedM copiedI "invalid" "_ret__classifyScalarAnswer_1" 0 outI rfl rfl
    (by simp [copiedM,copiedI,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyS := Inv32Temps.copy (fuel+7) t c copiedI done "secondPart" "_ret__classifyScalarAnswer_2" 0 outS rfl rfl
    (by simp [copiedI,done,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dm).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ di).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dd).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dp).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ db).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ df).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dg).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dz).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ called).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyM).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyI).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyS).trans
  change Stmt.evalList _ _ _ _ []=_
  rw [Stmt.evalList.eq_def]
end Inv45.GetterEarly
