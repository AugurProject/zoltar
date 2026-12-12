import Qst01ReservedGetterRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.ReservedGetter
open Public MainPublic
/-- Reserved scalar bits force the actual public selector to return Malformed,
without reading scalar ticks, bounds, or unit bytes. -/
theorem selector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (bad : answer &&& AllWordClassifier.reservedMask≠0)
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned final [.bytes malformedBytes])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  obtain ⟨after,preserved,body⟩ := execution fuel c rt q answer Q A bad fields scalar
  refine ⟨_,?_,selectorCallWithContext _ c before q answer after malformedBytes (.bytes malformedBytes)
    zeroValue body .direct⟩
  change after.state.storage=before.storage
  rw [preserved]
  rfl
#print axioms selector
end Inv45.ReservedGetter
