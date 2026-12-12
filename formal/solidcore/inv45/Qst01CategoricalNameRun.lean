import Qst01CategoricalBranch
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.CategoricalName
open Public Bytes MainPublic

def preparedEntry (r : Runtime) (q answer : Nat) :=
  MainPublic.entry (allocate r []) q answer (.memoryRef r.nextMemory)

theorem execution (fuel : Nat) (c : Context) (r : Runtime) (q answer count : Nat) (bs : List Nat)
    (Q : q<R) (A : answer<R) (C : count<R) (positive : count≠0)
    (fields : c.storageFields=model.core.storageFields)
    (stored : r.state.loadSlot (labelsSlot q)=count)
    (bytes : 0<answer → answer≤count → r.state.loadStorageBytesAt (labelSlot q (answer-1))=.ok bs) :
    Stmt.eval (fuel+8) model.core.table c (MainPublic.entry r q answer (.bytes [])) getter.body=
      pure (.returned (preparedEntry r q answer) [.bytes (namedBytes count answer bs)]) := by
  let t := model.core.table
  let initial := MainPublic.entry r q answer (.bytes [])
  let prepared := preparedEntry r q answer
  let s := prepared.pushScope.pushScope
  let v := s.declareLocal "labelCount" (.word count)
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+6) t c initial.pushScope "questionId" q Q rfl
    (by simp [initial,MainPublic.entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+6) t c initial.pushScope "answer" answer A rfl
    (by simp [initial,MainPublic.entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have loc : Stmt.eval (fuel+7) t c initial.pushScope Decimal.initRet.value=pure (.normal prepared.pushScope) := by
    change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "_ret0")=_
    rw [Stmt.eval]
    rfl
  have countRead := Public.lengthReads c s q fields rfl
  have saved : s.state.loadSlot (labelsSlot q)=count := stored
  rw [saved] at countRead
  have countWord : Inv40.Reads c s labelCountP.value count := Inv08.ReleaseQuote.readClean countRead C
  have declareCount := Add.declareWord (fuel+5) t "labelCount" countWord
  have cond : Inv40.Reads c v (Scalar.neZero (wvar "labelCount")).value 1 := by
    simpa only [ite_eq_right positive] using
      Scalar.nonzero (MulDiv.wordVar c v "labelCount" count C rfl) C
  have cat := branchExecution (fuel+2) c v q answer count bs A C fields stored rfl rfl rfl bytes
  have branch : Stmt.eval (fuel+6) t c v
      (Stmt_ifElse (Scalar.neZero (wvar "labelCount")) MainPublic.categorical Stmt_skip).value=
        pure (.returned v [.bytes (namedBytes count answer bs)]) := by
    change Stmt.eval _ _ _ _ (.ifElse _ _ .skip)=_
    rw [Inv32Blocks.branch (fuel+5) t c v _ _ _ true
      (show Expr.eval c v (Scalar.neZero (wvar "labelCount")).value=pure (.word 1,v) from cond _ (Nat.le_succ _))]
    exact cat
  have run : Stmt.evalList (fuel+6) t c s (MainPublic.steps.map Pattern.value)=
      pure (.returned v [.bytes (namedBytes count answer bs)]) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareCount).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ branch
  have inner : Stmt.eval (fuel+7) t c prepared.pushScope (block MainPublic.steps).value=
      pure (.returned prepared.pushScope [.bytes (namedBytes count answer bs)]) := by
    rw [show (block MainPublic.steps).value=Source.Stmt.block (MainPublic.steps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [run]
    rfl
  have cq : Stmt.eval (fuel+7) t c initial.pushScope (param "questionId").value=pure (.normal initial.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+7) t c initial.pushScope (param "answer").value=pure (.normal initial.pushScope) := cleanA
  rw [MainPublic.source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_])=_
  rw [Stmt.eval]
  dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ loc]
  rw [Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inner]
  rfl
#print axioms execution
end Inv45.CategoricalName
