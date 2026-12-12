import Qst01GetterEarlyRun
import Qst01ReservedSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.GetterEarly
open Public MainPublic

theorem selectorEarly (fuel : Nat) (c : Context) (before : State) (q answer outM outI outS : Nat)
    (Q : q<R) (A : answer<R) (early : outM=1 ∨ (outM=0 ∧ outI=1))
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (callee : ∀ (n : Nat) (rt : Runtime), rt.state.storage=before.storage →
      rt.lookupLocal? "_ic_arg_0"=some (.word q) → rt.lookupLocal? "_ic_arg_1"=some (.word answer) →
      Stmt.eval (n+6) model.core.table c rt
        (.internalCall classifyTargets MainClassifier.key [.var "_ic_arg_0",.var "_ic_arg_1"])=
        internalCallAssign rt classifyTargets [.word outM,.word outI,.word outS]) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned final [.bytes (earlyBytes outM)])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  obtain ⟨after,preserved,body⟩ := execution fuel c rt q answer outM outI outS Q A early fields scalar (by
    intro n caller same qLook aLook
    exact callee n caller (by rw [same];rfl) qLook aLook)
  refine ⟨_,?_,selectorCallWithContext _ c before q answer after (earlyBytes outM) (.bytes (earlyBytes outM))
    zeroValue body .direct⟩
  change after.state.storage=before.storage
  rw [preserved]
  rfl

theorem invalidSelector (fuel : Nat) (c : Context) (before : State) (q : Nat)
    (Q : q<R) (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 2895153088) c before [.word q,.word 0]=
        some (pure (.returned final [.bytes invalidBytes])) := by
  exact selectorEarly fuel c before q 0 0 1 0 Q (by decide) (by decide) fields zeroValue scalar (by
    intro n caller _ qLook aLook
    exact AllWordClassifier.invalidCall n c caller q 0 "_ic_arg_0" "_ic_arg_1"
      classifyTargets Q (by decide) (by rfl) (by rfl) qLook aLook)

theorem malformedSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (bad : MalformedPublic.scalarMalformed answer
      (wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2)))=1) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned final [.bytes malformedBytes])) := by
  by_cases clear : answer &&& AllWordClassifier.reservedMask=0
  · by_cases high : answer >>> 255=0
    · have value : AllWordClassifier.invalidMalformedValue answer=1 := by
        simpa only [MalformedPublic.scalarMalformed,ite_eq_left clear,ite_eq_left high] using bad
      exact selectorEarly fuel c before q answer 1 1 (AllWordClassifier.secondPart answer) Q A (by decide)
        fields zeroValue scalar (by
          intro n caller _ qLook aLook
          have run := AllWordClassifier.invalidCall n c caller q answer "_ic_arg_0" "_ic_arg_1"
            classifyTargets Q A clear high qLook aLook
          simpa only [value] using run)
    · let ticks := wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))
      have N : ticks<R := by
        change (_%R)<R
        exact Nat.mod_lt _ (by decide)
      have value : AllWordClassifier.malformedValue answer ticks=1 := by
        simpa only [MalformedPublic.scalarMalformed,ite_eq_left clear,ite_eq_right high] using bad
      exact selectorEarly fuel c before q answer 1 0 (AllWordClassifier.secondPart answer) Q A (by decide)
        fields zeroValue scalar (by
          intro n caller same qLook aLook
          have stored : wordBitRange 96 120 (caller.state.loadSlot (questionMemberSlot q 2))=ticks := by
            simp [State.loadSlot,same,ticks]
          have run := AllWordClassifier.nonInvalidCall n c caller q answer ticks "_ic_arg_0" "_ic_arg_1"
            classifyTargets Q A N clear high fields stored qLook aLook
          simpa only [value] using run)
  · exact ReservedGetter.selector fuel c before q answer Q A clear fields zeroValue scalar

theorem zeroTickName (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned final [.bytes (if answer=0 then invalidBytes else malformedBytes)])) := by
  by_cases zero : answer=0
  · subst answer
    exact invalidSelector fuel c before q Q fields zeroValue scalar
  · rw [ite_eq_right zero]
    apply malformedSelector fuel c before q answer Q A fields zeroValue scalar
    rw [ticks,AllWordClassifier.zeroTicks answer A,ite_eq_right zero]
#print axioms invalidSelector
#print axioms malformedSelector
#print axioms zeroTickName
end Inv45.GetterEarly
