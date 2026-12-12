import Qst01ClassifierInvalidReads
import Inv45MainClassifierRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.AllWordClassifier
open MainClassifier
def invalidEntry (r : Runtime) (q answer second : Nat) := r.withFrame [
  ("questionId",.word q),("answer",.word answer),("malformed",.word 0),
  ("invalid",.word 1),("secondPart",.word second)]

theorem invalidExecution (fuel : Nat) (c : Context) (r : Runtime) (q answer : Nat)
    (Q : q<R) (A : answer<R) (clear : answer &&& reservedMask=0) (high : answer >>> 255=0) :
    Stmt.eval (fuel+5) model.core.table c (entry r q answer 0) fn.body=
      pure (.returned (invalidEntry r q answer (secondPart answer))
        [.word (invalidMalformedValue answer),.word 1,.word (secondPart answer)]) := by
  let t := model.core.table
  let start := entry r q answer 0
  let flagged := invalidEntry r q answer 0
  let done := invalidEntry r q answer (secondPart answer)
  let s := start.pushScope.pushScope
  let i := flagged.pushScope.pushScope
  let f := i.declareLocal "firstPart" (.word (firstPart answer))
  let b := done.pushScope.pushScope.declareLocal "firstPart" (.word (firstPart answer))
  let values := [Value.word (invalidMalformedValue answer),.word 1,.word (secondPart answer)]
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "answer" answer A rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have reserved : Stmt.eval (fuel+3) t c s
      (Stmt_ifElse reservedExpr (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip).value=pure (.normal s) := by
    have no := MulDiv.branchFalse (fuel+2) t c s (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip _
      (by simpa only [ite_eq_left clear] using reservedWord c s answer A rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have invalidRun : Stmt.eval (fuel+3) t c s (assign "invalid" flag).value=pure (.normal i) :=
    assignBinary _ _ _ _ _ "invalid" 0 1 .eq (clean (shr (varP "answer") (num 255))).value (num 0).value rfl
      (by
        change Expr.evalFuel (flag.value.orderFuel+1) c s flag.value=_
        simpa only [ite_eq_left high] using invalidWord c s answer A rfl _ (Nat.le_succ _))
      (by simp [i,s,start,flagged,entry,invalidEntry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,
        Runtime.pushScope,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have firstRun : Stmt.eval (fuel+3) t c i (decl "firstPart" (Option_some firstP)).value=pure (.normal f) :=
    Inv32Hoist.declEval _ t c i "firstPart" .uint256 firstP.value (firstPart answer)
      (by
        change Expr.evalFuel (firstP.value.orderFuel+1) c i firstP.value=_
        exact firstWord c i answer A rfl _ (Nat.le_succ _)) rfl
  have secondRun : Stmt.eval (fuel+3) t c f (assign "secondPart" secondP).value=pure (.normal b) :=
    Inv32Assign.scalarCast _ _ _ _ _ "secondPart" 0 (secondPart answer) .uintCast 120 _ rfl
      (by
        change Expr.evalFuel (secondP.value.orderFuel+1) c f secondP.value=_
        exact secondWord c f answer A rfl _ (Nat.le_succ _))
      (by simp [f,b,i,flagged,done,invalidEntry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,
        Runtime.pushScope,Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have returned : Stmt.eval (fuel+2) t c b invalidReturn.value=pure (.returned b values) :=
    invalidReturnExecution (fuel+1) t c b answer rfl rfl
  have branch : Stmt.eval (fuel+3) t c b (Stmt_ifElse (varP "invalid") invalidReturn Stmt_skip).value=
      pure (.returned b values) := by
    change Stmt.eval _ _ _ _ (.ifElse (.var "invalid") _ .skip)=_
    rw [Inv32Blocks.branch (fuel+2) t c b _ _ _ true (Inv32Guards.readWord _ _ _ _ _ (by rfl))]
    exact returned
  have run : Stmt.evalList (fuel+3) t c s (steps.map Pattern.value)=pure (.returned b values) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ reserved).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ invalidRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ firstRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ secondRun).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ branch
  have inner : Stmt.eval (fuel+4) t c start.pushScope (block steps).value=
      pure (.returned done.pushScope values) := by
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
  change Stmt.eval _ _ _ _ (.block [_,_,_,_,_,_])=_
  rw [Stmt.eval]
  dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip]
  rw [Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inner]
  rfl
#print axioms invalidExecution
end Inv45.AllWordClassifier
