import Inv45MainGetterJoin
import Inv45ListExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainPublic
open Public

def classifying (r : Runtime) (q answer second returned : Nat) := r.withFrame [
  ("_ret__classifyScalarAnswer_2",.word returned),("_ret__classifyScalarAnswer_1",.word 0),
  ("_ret__classifyScalarAnswer_0",.word 0),("_ic_arg_1",.word answer),("_ic_arg_0",.word q),
  ("secondPart",.word second),("invalid",.word 0),("malformed",.word 0),("labelCount",.word 0)]

private theorem defaultDecl (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name : String) :
    Stmt.eval (fuel+1) t c r (boolDecl name).value=pure (.normal (r.declareLocal name (.word 0))) := by
  change Stmt.eval _ _ _ _ (.varDecl .bool name none)=_
  rw [Stmt.eval];dsimp only;rw [Ty.defaultValue]

theorem classifyRun (fuel : Nat) (c : Context) (r : Runtime) (q n k : Nat)
    (Q : q<R) (N : n<Answer.radix) (pos : 0<n) (valid : k≤n)
    (fields : c.storageFields=model.core.storageFields)
    (stored : wordBitRange 96 120 (r.state.loadSlot (questionMemberSlot q 2))=n)
    (questionHere : r.lookupLocal? "questionId"=some (.word q))
    (answerHere : r.lookupLocal? "answer"=some (.word (Answer.encode n k))) :
    Stmt.evalList (fuel+8) model.core.table c (r.withFrame [("labelCount",.word 0)])
      (classifySteps.map Pattern.value)=pure (.normal (classifying r q (Answer.encode n k) k k)) := by
  let t := model.core.table
  let s := r.withFrame [("labelCount",.word 0)]
  let m := s.declareLocal "malformed" (.word 0)
  let i := m.declareLocal "invalid" (.word 0)
  let d := i.declareLocal "secondPart" (.word 0)
  let a := d.declareLocal "_ic_arg_0" (.word q)
  let b := a.declareLocal "_ic_arg_1" (.word (Answer.encode n k))
  let f := b.declareLocal "_ret__classifyScalarAnswer_0" (.word 0)
  let g := f.declareLocal "_ret__classifyScalarAnswer_1" (.word 0)
  let init := g.declareLocal "_ret__classifyScalarAnswer_2" (.word 0)
  let captured := classifying r q (Answer.encode n k) 0 k
  let done := classifying r q (Answer.encode n k) k k
  have qLook : d.lookupLocal? "questionId"=some (.word q) := by
    simpa [d,i,m,s,Runtime.declareLocal,Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using questionHere
  have aLook : a.lookupLocal? "answer"=some (.word (Answer.encode n k)) := by
    simpa [a,d,i,m,s,Runtime.declareLocal,Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?] using answerHere
  have dm := defaultDecl (fuel+7) t c s "malformed"
  have di := defaultDecl (fuel+7) t c m "invalid"
  have dd := Inv32FloorStart.zero (fuel+7) t c i "secondPart"
  have da := Add.declareWord (fuel+7) t "_ic_arg_0" (MulDiv.wordVar c d "questionId" q Q qLook)
  have db := Add.declareWord (fuel+7) t "_ic_arg_1" (MulDiv.wordVar c a "answer" _ (Answer.fit n k N valid) aLook)
  have df := defaultDecl (fuel+7) t c b "_ret__classifyScalarAnswer_0"
  have dg := defaultDecl (fuel+7) t c f "_ret__classifyScalarAnswer_1"
  have dz := Inv32FloorStart.zero (fuel+7) t c g "_ret__classifyScalarAnswer_2"
  have ev := MainClassifier.call (fuel+1) c init q n k "_ic_arg_0" "_ic_arg_1" classifyTargets Q N pos valid fields stored rfl rfl
  have assigned : internalCallAssign init classifyTargets [.word 0,.word 0,.word k]=pure (.normal captured) := by
    simp [internalCallAssign,classifyTargets,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,init,g,f,b,a,d,i,m,s,captured,classifying,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have called : Stmt.eval (fuel+8) t c init classifierCall.value=pure (.normal captured) :=
    Inv32Internal.capture _ _ _ _ _ classifyTargets _ (ev.trans assigned)
  have copyM := Inv32Temps.copy (fuel+7) t c captured captured "malformed" "_ret__classifyScalarAnswer_0" 0 0 rfl rfl (by simp [captured,classifying,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyI := Inv32Temps.copy (fuel+7) t c captured captured "invalid" "_ret__classifyScalarAnswer_1" 0 0 rfl rfl (by simp [captured,classifying,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have copyS := Inv32Temps.copy (fuel+7) t c captured done "secondPart" "_ret__classifyScalarAnswer_2" 0 k rfl rfl (by simp [captured,done,classifying,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have skipM : Stmt.eval (fuel+8) t c done (Stmt_ifElse (varP "malformed") malformedP Stmt_skip).value=pure (.normal done) := by
    have no := MulDiv.branchFalse (fuel+7) t c done malformedP Stmt_skip (varP "malformed") (Inv08.localReads c done "malformed" 0 rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have skipI : Stmt.eval (fuel+8) t c done (Stmt_ifElse (varP "invalid") invalidP Stmt_skip).value=pure (.normal done) := by
    have no := MulDiv.branchFalse (fuel+7) t c done invalidP Stmt_skip (varP "invalid") (Inv08.localReads c done "invalid" 0 rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dm).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ di).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dd).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ da).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ db).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ df).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dg).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ dz).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ called).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyM).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyI).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ copyS).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipM).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipI).trans
  change Stmt.evalList (fuel+8) t c done []=_
  rw [Stmt.evalList.eq_def]

#print axioms classifyRun
end Inv45.MainPublic
