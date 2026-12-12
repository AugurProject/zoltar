import Qst01CompleteClassifier
import Qst01ClassifierCanonical
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MalformedPublic
open Public
/-- The actual public selector accepts only canonical Invalid for a zero-tick,
zero-label storage record. No creation-time premise is assumed. -/
theorem zeroTickSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (if answer=0 then 0 else 1)])) := by
  simpa only [ticks,AllWordClassifier.zeroTicks answer A] using
    scalarSelector fuel c before q answer Q A fields zeroValue scalar
#print axioms zeroTickSelector
end Inv45.MalformedPublic
