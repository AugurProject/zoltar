import Qst01MalformedCall
import Qst01ClassifierInvalidCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.MalformedPublic
open Public

theorem reservedSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (bad : answer &&& AllWordClassifier.reservedMask≠0)
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word 1])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  have body := execution fuel c rt q answer 1 0 0 Q A fields scalar (by
    intro n caller _ qLook aLook
    exact AllWordClassifier.reservedCall n c caller q answer "_ic_arg_0" "_ic_arg_1"
      MainPublic.classifyTargets Q A bad qLook aLook)
  refine ⟨_,?_,selectorCall _ c before q answer 1 (entry rt q answer 1)
    zeroValue (by decide) body rfl⟩
  rfl

/-- The public malformed classifier for every word with clear reserved bits and
set high flag, reading the actual packed tick count, including zero. -/
theorem highBitSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (clear : answer &&& AllWordClassifier.reservedMask=0)
    (high : answer >>> 255≠0) (fields : c.storageFields=model.core.storageFields)
    (zeroValue : c.value=0) (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (AllWordClassifier.malformedValue answer
          (wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))))])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  let ticks := wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))
  have N : ticks<R := by
    change (_%R)<R
    exact Nat.mod_lt _ (by decide)
  have stored : wordBitRange 96 120 (rt.state.loadSlot (questionMemberSlot q 2))=ticks := rfl
  have body := execution fuel c rt q answer (AllWordClassifier.malformedValue answer ticks) 0
    (AllWordClassifier.secondPart answer) Q A fields scalar (by
      intro n caller same qLook aLook
      exact AllWordClassifier.nonInvalidCall n c caller q answer ticks "_ic_arg_0" "_ic_arg_1"
        MainPublic.classifyTargets Q A N clear high fields (by rw [same];exact stored) qLook aLook)
  have boolean : AllWordClassifier.malformedValue answer ticks=0 ∨
      AllWordClassifier.malformedValue answer ticks=1 := by
    unfold AllWordClassifier.malformedValue
    split
    · exact .inr rfl
    · exact .inl rfl
  refine ⟨_,?_,selectorCall _ c before q answer _
    (entry rt q answer (AllWordClassifier.malformedValue answer ticks)) zeroValue boolean body rfl⟩
  rfl
/-- The remaining scalar branch returns before reading tick storage. -/
theorem invalidSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (clear : answer &&& AllWordClassifier.reservedMask=0)
    (high : answer >>> 255=0) (fields : c.storageFields=model.core.storageFields)
    (zeroValue : c.value=0) (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (AllWordClassifier.invalidMalformedValue answer)])) := by
  let rt := {publicEntry c before q answer with locals:=[]}
  have body := execution fuel c rt q answer (AllWordClassifier.invalidMalformedValue answer) 1
    (AllWordClassifier.secondPart answer) Q A fields scalar (by
      intro n caller _ qLook aLook
      exact AllWordClassifier.invalidCall n c caller q answer "_ic_arg_0" "_ic_arg_1"
        MainPublic.classifyTargets Q A clear high qLook aLook)
  have boolean : AllWordClassifier.invalidMalformedValue answer=0 ∨
      AllWordClassifier.invalidMalformedValue answer=1 := by
    unfold AllWordClassifier.invalidMalformedValue
    split
    · exact .inl rfl
    · exact .inr rfl
  refine ⟨_,?_,selectorCall _ c before q answer _
    (entry rt q answer (AllWordClassifier.invalidMalformedValue answer)) zeroValue boolean body rfl⟩
  rfl

/-- The complete scalar classifier's actual bit-level rule. -/
def scalarMalformed (answer ticks : Nat) :=
  if answer &&& AllWordClassifier.reservedMask=0 then
    if answer >>> 255=0 then AllWordClassifier.invalidMalformedValue answer
    else AllWordClassifier.malformedValue answer ticks
  else 1

theorem scalarSelector (fuel : Nat) (c : Context) (before : State) (q answer : Nat)
    (Q : q<R) (A : answer<R) (fields : c.storageFields=model.core.storageFields)
    (zeroValue : c.value=0) (scalar : before.loadSlot (labelsSlot q)=0) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+12) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned final [.word (scalarMalformed answer
          (wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))))])) := by
  by_cases clear : answer &&& AllWordClassifier.reservedMask=0
  · by_cases high : answer >>> 255=0
    · simpa only [scalarMalformed,ite_eq_left clear,ite_eq_left high] using
        invalidSelector fuel c before q answer Q A clear high fields zeroValue scalar
    · simpa only [scalarMalformed,ite_eq_left clear,ite_eq_right high] using
        highBitSelector fuel c before q answer Q A clear high fields zeroValue scalar
  · simpa only [scalarMalformed,ite_eq_right clear] using
      reservedSelector fuel c before q answer Q A clear fields zeroValue scalar
#print axioms reservedSelector
#print axioms highBitSelector
#print axioms invalidSelector
#print axioms scalarSelector
end Inv45.MalformedPublic
