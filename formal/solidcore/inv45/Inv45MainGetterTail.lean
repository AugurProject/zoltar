import Inv45MainGetterClassify
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainPublic
open Public Bytes

def returnSteps := [aliasQuestion,Format.blank Format.temp0,scalarJoin,ret (varP Format.temp0)]

theorem tailRun (fuel : Nat) (c : Context) (base : Runtime) (q n k : Nat) (lo hi : Int) (unit : List Nat)
    (fields : c.storageFields=model.core.storageFields)
    (look : base.lookupLocal? "questionId"=some (.word q))
    (ticks : wordBitRange 96 120 (base.state.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (base.state.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (base.state.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : base.state.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (pos : 0<n) (valid : k≤n) (len : unit.length<R) (sane : ∀ch∈unit,ch<256)
    (cap : c.memoryAllocationLimit?=none) :
    ∃after out, Decimal.Holds after (Text.label (Scale.display lo (hi-lo).toNat n k) unit n (Scale.tag (hi-lo).toNat n k)) out ∧
      Stmt.evalList (fuel+108) model.core.table c (classifying base q (Answer.encode n k) k k)
        (returnSteps.map Pattern.value)=pure (.returned after [out]) := by
  let t := model.core.table
  let r := classifying base q (Answer.encode n k) k k
  let s := r.declareLocal "question" (questionRef q)
  let a := allocate s []
  let start := a.declareLocal Format.temp0 (.memoryRef s.nextMemory)
  have qLook : r.lookupLocal? "questionId"=some (.word q) := by
    simpa [r,classifying,Runtime.withFrame,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?] using look
  have bindRun := aliasRun (fuel+107) t c r q fields qLook
  have blank := Bytes.blank (fuel+107) t c s Format.temp0
  have shape : start=a.declareLocal Format.temp0 (.memoryRef (start.nextMemory-1)) := by rfl
  have aliasLook : start.lookupLocal? "question"=some (questionRef q) := by rfl
  have secondLook : start.lookupLocal? "secondPart"=some (.word k) := by rfl
  have outer : start.lookupLocal? Format.temp0=some (.memoryRef (start.nextMemory-1)) := by rfl
  obtain ⟨after,id,bound,cell,join⟩ := innerJoin fuel c start a q n k lo hi unit shape aliasLook secondLook outer
    ticks low high bytes N L H rise pos valid len sane cap
  let done := (localsOf after a).declareLocal Format.temp0 (.memoryRef id)
  have ret := Bytes.retRef (fuel+107) t c done Format.temp0 id (declarePtr _ _ _)
  refine ⟨done,.memoryRef id,.ref bound cell,?_⟩
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ bindRun).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ blank).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ join).trans
  exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ ret

#print axioms tailRun
end Inv45.MainPublic
