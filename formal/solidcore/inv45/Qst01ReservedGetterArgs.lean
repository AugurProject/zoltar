import Qst01ReservedCall
import Inv45MainGetterClassify
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.ReservedGetter
open Public MainPublic
abbrev malformedBytes : List Nat := [77,97,108,102,111,114,109,101,100]
def classified (r : Runtime) (q a returned malformed : Nat) := r.withFrame [
  ("_ret__classifyScalarAnswer_2",.word 0),("_ret__classifyScalarAnswer_1",.word 0),
  ("_ret__classifyScalarAnswer_0",.word returned),("_ic_arg_1",.word a),("_ic_arg_0",.word q),
  ("secondPart",.word 0),("invalid",.word 0),("malformed",.word malformed),("labelCount",.word 0)]
private theorem defaultDecl (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (fuel+1) t c r (boolDecl name).value=pure (.normal (r.declareLocal name (.word 0))) := by
  change Stmt.eval _ _ _ _ (.varDecl .bool name none)=_
  rw [Stmt.eval]
  dsimp only
  rw [Ty.defaultValue]

theorem classifyReserved (fuel : Nat) (c : Context) (r : Runtime) (q a : Nat)
    (Q : q<R) (A : a<R) (bad : a &&& AllWordClassifier.reservedMask≠0)
    (questionHere : r.lookupLocal? "questionId"=some (.word q))
    (answerHere : r.lookupLocal? "answer"=some (.word a)) :
    Stmt.evalList (fuel+8) model.core.table c (r.withFrame [("labelCount",.word 0)])
      (classifySteps.map Pattern.value)=pure (.returned (classified r q a 1 1) [.bytes malformedBytes]) := by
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
  let captured := classified r q a 1 0
  let done := classified r q a 1 1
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
  have ev := AllWordClassifier.reservedCall (fuel+1) c init q a "_ic_arg_0" "_ic_arg_1" classifyTargets Q A bad rfl rfl
  have assigned : internalCallAssign init classifyTargets [.word 1,.word 0,.word 0]=pure (.normal captured) := by
    simp [internalCallAssign,classifyTargets,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,init,g,f,b,p,d,i,m,s,captured,classified,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have called : Stmt.eval (fuel+8) t c init classifierCall.value=pure (.normal captured) :=
    Inv32Internal.capture _ _ _ _ _ classifyTargets _ (ev.trans assigned)
  have copyM := Inv32Temps.copy (fuel+7) t c captured done "malformed" "_ret__classifyScalarAnswer_0" 0 1 rfl rfl
    (by simp [captured,done,classified,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyI := Inv32Temps.copy (fuel+7) t c done done "invalid" "_ret__classifyScalarAnswer_1" 0 0 rfl rfl
    (by simp [done,classified,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyS := Inv32Temps.copy (fuel+7) t c done done "secondPart" "_ret__classifyScalarAnswer_2" 0 0 rfl rfl
    (by simp [done,classified,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have returned : Stmt.eval (fuel+7) t c done MainPublic.malformedP.value=pure (.returned done [.bytes malformedBytes]) := by
    rw [Stmt.eval]
    rfl
  have malformed : Stmt.eval (fuel+8) t c done
      (Stmt_ifElse (varP "malformed") MainPublic.malformedP Stmt_skip).value=pure (.returned done [.bytes malformedBytes]) := by
    change Stmt.eval _ _ _ _ (.ifElse (.var "malformed") _ .skip)=_
    rw [Inv32Blocks.branch (fuel+7) t c done _ _ _ true (Inv32Guards.readWord _ _ _ _ _ (by rfl))]
    exact returned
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
  exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ malformed
end Inv45.ReservedGetter
