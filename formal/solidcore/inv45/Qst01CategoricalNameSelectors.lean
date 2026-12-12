import Qst01CategoricalNameRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.CategoricalName
open Public
private theorem sameBytes (s t : State) (eqn : s.storage=t.storage) (slot : Nat) :
    s.loadStorageBytesAt slot=t.loadStorageBytesAt slot := by
  have slots (key : Nat) : s.loadSlot key=t.loadSlot key := by simp [State.loadSlot,eqn]
  have long (count i : Nat) : s.loadStorageBytesLongSlots slot i count=t.loadStorageBytesLongSlots slot i count := by
    induction count generalizing i with
    | zero => rfl
    | succ n ih => simp only [State.loadStorageBytesLongSlots,slots,ih]
  simp only [State.loadStorageBytesAt,slots,long]

theorem selector (fuel : Nat) (c : Context) (before : State) (q answer count : Nat) (bs : List Nat)
    (Q : q<R) (A : answer<R) (C : count<R) (positive : count≠0)
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (stored : before.loadSlot (labelsSlot q)=count)
    (bytes : 0<answer → answer≤count → before.loadStorageBytesAt (labelSlot q (answer-1))=.ok bs) :
    ∃ final, final.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+8) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned final [.bytes (namedBytes count answer bs)])) := by
  let rt := {MainPublic.publicEntry c before q answer with locals:=[]}
  have body := execution fuel c rt q answer count bs Q A C positive fields stored (by
    intro nonzero valid
    exact (sameBytes rt.state before rfl _).trans (bytes nonzero valid))
  refine ⟨_,?_,MainPublic.selectorCallWithContext _ c before q answer (preparedEntry rt q answer)
    (namedBytes count answer bs) (.bytes (namedBytes count answer bs)) zeroValue body .direct⟩
  rfl

theorem malformedExactly (count answer : Nat) (bs : List Nat)
    (safe : 0<answer → answer≤count → bs≠GetterEarly.malformedBytes) :
    namedBytes count answer bs=GetterEarly.malformedBytes ↔ count<answer := by
  by_cases zero : answer=0
  · subst answer
    simp [namedBytes,GetterEarly.invalidBytes,GetterEarly.malformedBytes]
  · rw [namedBytes,ite_eq_right zero]
    by_cases over : count<answer
    · simp [over]
    · rw [ite_eq_right over]
      constructor
      · intro same
        exact (safe (by omega) (by omega) same).elim
      · intro same
        exact (over same).elim

theorem publicCoherence (fuel : Nat) (c : Context) (before : State) (q answer count : Nat) (bs : List Nat)
    (Q : q<R) (A : answer<R) (C : count<R) (positive : count≠0)
    (fields : c.storageFields=model.core.storageFields) (zeroValue : c.value=0)
    (stored : before.loadSlot (labelsSlot q)=count)
    (bytes : 0<answer → answer≤count → before.loadStorageBytesAt (labelSlot q (answer-1))=.ok bs)
    (safe : 0<answer → answer≤count → bs≠GetterEarly.malformedBytes) :
    ∃ named classified out flag, named.storage=before.storage ∧ classified.storage=before.storage ∧
      model.callTargetWithContextTree (fuel+8) (.selector 2895153088) c before [.word q,.word answer]=
        some (pure (.returned named [.bytes out])) ∧
      model.callTargetWithContextTree (fuel+8) (.selector 0x29d637e6) c before [.word q,.word answer]=
        some (pure (.returned classified [.word flag])) ∧
      (out=GetterEarly.malformedBytes ↔ flag=1) := by
  obtain ⟨named,preserved,nameCall⟩ := selector fuel c before q answer count bs Q A C positive fields zeroValue stored bytes
  obtain ⟨classified,flagPreserved,flagCall⟩ := MalformedPublic.categoricalSelector (fuel+3) c before q answer count Q A C positive fields zeroValue stored
  refine ⟨named,classified,namedBytes count answer bs,(if count<answer then 1 else 0),preserved,flagPreserved,nameCall,flagCall,?_⟩
  rw [malformedExactly count answer bs safe]
  split <;> simp_all
#print axioms selector
#print axioms publicCoherence
end Inv45.CategoricalName
