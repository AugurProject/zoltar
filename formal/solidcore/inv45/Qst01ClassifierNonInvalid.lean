import Qst01ClassifierBooleans
import Inv45MainClassifierRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.AllWordClassifier
open MainClassifier
def classifiedEntry (r : Runtime) (q answer malformed : Nat) := r.withFrame [
  ("questionId",.word q),("answer",.word answer),("malformed",.word malformed),
  ("invalid",.word 0),("secondPart",.word (secondPart answer))]
theorem nonInvalidExecution (fuel : Nat) (c : Context) (r : Runtime) (q answer n : Nat)
    (Q : q<R) (A : answer<R) (N : n<R)
    (clear : answer &&& reservedMask=0) (high : answer >>> 255≠0)
    (fields : c.storageFields=model.core.storageFields)
    (stored : wordBitRange 96 120 (r.state.loadSlot (Public.questionMemberSlot q 2))=n) :
    Stmt.eval (fuel+5) model.core.table c (entry r q answer 0) fn.body=
      pure (.normal (classifiedEntry r q answer (malformedValue answer n))) := by
  let t := model.core.table
  let start := entry r q answer 0
  let done := classifiedEntry r q answer (malformedValue answer n)
  let middle := classifiedEntry r q answer 0
  let s := start.pushScope.pushScope
  let a := s.declareLocal "firstPart" (.word (firstPart answer))
  let b := middle.pushScope.pushScope.declareLocal "firstPart" (.word (firstPart answer))
  let v := b.declareLocal "numTicks" (.word n)
  let completed := done.pushScope.pushScope.declareLocal "firstPart" (.word (firstPart answer)) |>.declareLocal "numTicks" (.word n)
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "answer" answer A rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have reserved : Stmt.eval (fuel+3) t c s (Stmt_ifElse reservedExpr (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip).value=pure (.normal s) := by
    have no := MulDiv.branchFalse (fuel+2) t c s (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip _
      (by simpa only [ite_eq_left clear] using reservedWord c s answer A rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have invalidRun : Stmt.eval (fuel+3) t c s (assign "invalid" flag).value=pure (.normal s) :=
    assignBinary _ _ _ _ _ "invalid" 0 0 .eq (clean (shr (varP "answer") (num 255))).value (num 0).value rfl
      (by
        change Expr.evalFuel (flag.value.orderFuel+1) c s flag.value=_
        simpa only [ite_eq_right high] using invalidWord c s answer A rfl _ (Nat.le_succ _))
      (by simp [s,start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have firstRun : Stmt.eval (fuel+3) t c s (decl "firstPart" (Option_some firstP)).value=pure (.normal a) :=
    Inv32Hoist.declEval _ t c s "firstPart" .uint256 firstP.value (firstPart answer)
      (by
        change Expr.evalFuel (firstP.value.orderFuel+1) c s firstP.value=_
        exact firstWord c s answer A rfl _ (Nat.le_succ _)) rfl
  have secondRun : Stmt.eval (fuel+3) t c a (assign "secondPart" secondP).value=pure (.normal b) :=
    Inv32Assign.scalarCast _ _ _ _ _ "secondPart" 0 (secondPart answer) .uintCast 120 _ rfl
      (by
        change Expr.evalFuel (secondP.value.orderFuel+1) c a secondP.value=_
        exact secondWord c a answer A rfl _ (Nat.le_succ _))
      (by simp [a,b,s,start,middle,classifiedEntry,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have invalidSkip : Stmt.eval (fuel+3) t c b (Stmt_ifElse (varP "invalid") invalidReturn Stmt_skip).value=pure (.normal b) := by
    have no := MulDiv.branchFalse (fuel+2) t c b invalidReturn Stmt_skip (varP "invalid") (Inv08.localReads c b "invalid" 0 rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have ticksRun : Stmt.eval (fuel+3) t c b (decl "numTicks" (Option_some ticksP)).value=pure (.normal v) :=
    Inv32Hoist.declEval _ t c b "numTicks" .uint256 ticksP.value n
      (ticksRead c b q n N fields rfl stored) rfl
  have malformedRun : Stmt.eval (fuel+3) t c v (assign "malformed" malformedP).value=pure (.normal completed) := by
    apply assignBinary _ _ _ _ _ "malformed" 0 (malformedValue answer n) .boolOr
      (Expr_binary BinaryOp_eq (wvar "numTicks") (num 0)).value
      (.binary .ne sumP.value (wvar "numTicks").value) rfl
      (by
        change Expr.evalFuel (malformedP.value.orderFuel+1) c v malformedP.value=_
        exact malformedWord c v answer n N rfl rfl rfl _ (Nat.le_succ _))
    simp [completed,v,b,done,middle,classifiedEntry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have run : Stmt.evalList (fuel+3) t c s (steps.map Pattern.value)=pure (.normal completed) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ reserved).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ invalidRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ firstRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ secondRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ invalidSkip).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ ticksRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ malformedRun).trans
    change Stmt.evalList (fuel+3) t c completed []=_
    rw [Stmt.evalList.eq_def]
  have inner : Stmt.eval (fuel+4) t c start.pushScope (block steps).value=pure (.normal done.pushScope) := by
    rw [show (block steps).value=Source.Stmt.block (steps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [run]
    rfl
  have skip : Stmt.eval (fuel+4) t c start.pushScope Stmt_skip.value=pure (.normal start.pushScope) := by
    change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval]
  have cq : Stmt.eval (fuel+4) t c start.pushScope (param "questionId").value=pure (.normal start.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+4) t c start.pushScope (param "answer").value=pure (.normal start.pushScope) := cleanA
  rw [source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_,_,_])=_
  rw [Stmt.eval];dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ inner,Stmt.evalList]
  rfl

#print axioms nonInvalidExecution
end Inv45.AllWordClassifier
