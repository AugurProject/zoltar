import Inv45MainGetterTail
import Inv45MainPublicReturnCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainPublic
open Public Bytes

def entry (r : Runtime) (q answer : Nat) (ret : Value) := r.withFrame [
  ("questionId",.word q),("answer",.word answer),("_ret0",ret)]

theorem execution (fuel : Nat) (c : Context) (r : Runtime) (q n k : Nat) (lo hi : Int) (unit : List Nat)
    (Q : q<R) (fields : c.storageFields=model.core.storageFields)
    (scalar : r.state.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (r.state.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (r.state.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : r.state.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (pos : 0<n) (valid : k≤n) (len : unit.length<R) (sane : ∀ch∈unit,ch<256)
    (cap : c.memoryAllocationLimit?=none) :
    ∃after out, Decimal.Holds after (Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k)) out ∧
      Stmt.eval (fuel+116) model.core.table c (entry r q (Answer.encode n k) (.bytes [])) getter.body=pure (.returned after [out]) := by
  let t := model.core.table
  let answer := Answer.encode n k
  let initial := entry r q answer (.bytes [])
  let a := allocate r []
  let prepared := entry a q answer (.memoryRef r.nextMemory)
  let base := prepared.pushScope
  let s := base.pushScope
  let v := s.declareLocal "labelCount" (.word 0)
  have W := Answer.fit n k N valid
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+114) t c initial.pushScope "questionId" q Q rfl
    (by simp [initial,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+114) t c initial.pushScope "answer" answer W rfl
    (by simp [initial,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have loc : Stmt.eval (fuel+115) t c initial.pushScope Decimal.initRet.value=pure (.normal prepared.pushScope) := by
    change Stmt.eval _ _ _ _ (.memoryLocalize .bytesCalldata "_ret0")=_
    rw [Stmt.eval];rfl
  have count := Public.lengthReads c s q fields rfl
  have zero : s.state.loadSlot (labelsSlot q)=0 := scalar
  rw [zero] at count
  have readCount : Inv40.Reads c s labelCountP.value 0 := Inv08.ReleaseQuote.readClean count (by decide)
  have declareCount := Add.declareWord (fuel+113) t "labelCount" readCount
  have cond : Inv40.Reads c v (Scalar.neZero (wvar "labelCount")).value 0 := by
    exact Scalar.nonzero (MulDiv.wordVar c v "labelCount" 0 (by decide) rfl) (by decide)
  have skipCat : Stmt.eval (fuel+114) t c v (Stmt_ifElse (Scalar.neZero (wvar "labelCount")) categorical Stmt_skip).value=pure (.normal v) := by
    have no := MulDiv.branchFalse (fuel+113) t c v categorical Stmt_skip _ cond
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have classify := classifyRun (fuel+106) c base q n k Q N pos valid fields ticks rfl rfl
  obtain ⟨after,out,holds,tail⟩ := tailRun (fuel+6) c base q n k lo hi unit fields rfl ticks low high bytes N L H rise pos valid len sane cap
  have rest : Stmt.evalList (fuel+114) t c v ((classifySteps++returnSteps).map Pattern.value)=pure (.returned after [out]) := by
    rw [List.map_append]
    exact (Public.appendNormal _ _ _ _ _ _ _ classify).trans tail
  have run : Stmt.evalList (fuel+114) t c s (steps.map Pattern.value)=pure (.returned after [out]) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareCount).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipCat).trans
    exact rest
  have inner := Inv32FloorFastPath.blockReturned (fuel+114) t c prepared.pushScope after _ [out] run
  refine ⟨after.popScope.popScope,out,?_,?_⟩
  · cases holds with | direct => exact .direct | ref b h => exact .ref b h
  · rw [source]
    apply Inv32FloorFastPath.blockReturned (fuel+115) t c initial after.popScope _
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ cleanQ).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ cleanA).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ loc).trans
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inner

#print axioms execution
end Inv45.MainPublic
