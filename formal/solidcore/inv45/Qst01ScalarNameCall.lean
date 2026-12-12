import Qst01ScalarNameSpec
import Inv45MainGetterRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv45.NameSpec
open Public
private theorem sameBytes (s t : State) (eqn : s.storage=t.storage) (slot : Nat) :
    s.loadStorageBytesAt slot=t.loadStorageBytesAt slot := by
  have slots (key : Nat) : s.loadSlot key=t.loadSlot key := by simp [State.loadSlot,eqn]
  have long (count i : Nat) : s.loadStorageBytesLongSlots slot i count=t.loadStorageBytesLongSlots slot i count := by
    induction count generalizing i with
    | zero => rfl
    | succ n ih => simp only [State.loadStorageBytesLongSlots,slots,ih]
  simp only [State.loadStorageBytesAt,slots,long]

private theorem defaultCall (fuel : Nat) (target : CallTarget) (before : State) (args : List Value) :
    model.callTargetWithContextTree fuel target model.core.context before args=model.callTree fuel target before args := by
  unfold TypeCheck.CheckedContract.callTargetWithContextTree TypeCheck.CheckedContract.callTree Contract.call
  rfl

theorem scalarCall (fuel : Nat) (before : State) (q answer n : Nat) (lo hi : Int) (unit : List Nat)
    (Q : q<R) (A : answer<R)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : before.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (len : unit.length<R) (sane : ∀ch∈unit,ch<256) :
    ∃ final, model.callTree (fuel+116) (.selector 2895153088) before [.word q,.word answer]=
      some (pure (.returned final [.bytes (scalarBytes lo hi unit n answer)])) := by
  let c := model.core.context
  by_cases bad : MalformedPublic.scalarMalformed answer n=1
  · obtain ⟨final,_,run⟩ := GetterEarly.malformedSelector (fuel+104) c before q answer Q A rfl rfl scalar
      (by simpa only [ticks] using bad)
    refine ⟨final,?_⟩
    rw [←defaultCall]
    simpa only [scalarBytes,ite_eq_left bad] using run
  · by_cases zero : answer=0
    · subst answer
      obtain ⟨final,_,run⟩ := GetterEarly.invalidSelector (fuel+104) c before q Q rfl rfl scalar
      refine ⟨final,?_⟩
      rw [←defaultCall]
      rw [scalarBytes,ite_eq_right bad]
      exact run
    · have well : MalformedPublic.scalarMalformed answer n=0 := by
        rcases AllWordClassifier.scalarBoolean answer n with value|value
        · exact value
        · exact (bad value).elim
      rcases AllWordClassifier.acceptedCases answer n A well with same|⟨positive,valid,encoded⟩
      · exact (zero same).elim
      · let k := AllWordClassifier.secondPart answer
        let rt := {MainPublic.publicEntry c before q (Answer.encode n k) with locals:=[]}
        obtain ⟨after,out,holds,body⟩ := MainPublic.execution fuel c rt q n k lo hi unit Q rfl scalar ticks low high
          ((sameBytes rt.state before rfl _).trans bytes) N L H rise positive valid len sane rfl
        have run := MainPublic.selectorCall (fuel+116) before q (Answer.encode n k) after _ out rfl body holds
        refine ⟨{after.state with constructorOutput? := none,rawReturnData? := none},?_⟩
        rw [scalarBytes,ite_eq_right bad,ite_eq_right zero]
        rw [show Answer.encode n k=answer from encoded.symm] at run
        exact run

/-- The actual public name agrees with the scalar malformed classifier under
exactly the existing formatter's physical scalar-data bounds. -/
theorem scalarCoherence (fuel : Nat) (before : State) (q answer n : Nat) (lo hi : Int) (unit : List Nat)
    (Q : q<R) (A : answer<R)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : before.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (len : unit.length<R) (sane : ∀ch∈unit,ch<256) :
    ∃ final bs, model.callTree (fuel+116) (.selector 2895153088) before [.word q,.word answer]=
      some (pure (.returned final [.bytes bs])) ∧
      (bs=GetterEarly.malformedBytes ↔ MalformedPublic.scalarMalformed answer n=1) := by
  obtain ⟨final,run⟩ := scalarCall fuel before q answer n lo hi unit Q A scalar ticks low high bytes N L H rise len sane
  exact ⟨final,_,run,malformedExactly lo hi unit n answer⟩
/-- Both actual public selectors agree on whether a scalar answer is Malformed. -/
theorem scalarPublicCoherence (fuel : Nat) (before : State) (q answer n : Nat) (lo hi : Int) (unit : List Nat)
    (Q : q<R) (A : answer<R)
    (scalar : before.loadSlot (labelsSlot q)=0)
    (ticks : wordBitRange 96 120 (before.loadSlot (questionMemberSlot q 2))=n)
    (low : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 3))=Signed.word lo)
    (high : wordBitRange 0 256 (before.loadSlot (questionMemberSlot q 4))=Signed.word hi)
    (bytes : before.loadStorageBytesAt (questionMemberSlot q 5)=.ok unit)
    (N : n<2^120) (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (len : unit.length<R) (sane : ∀ch∈unit,ch<256) :
    ∃ named classified bs flag,
      model.callTree (fuel+116) (.selector 2895153088) before [.word q,.word answer]=
        some (pure (.returned named [.bytes bs])) ∧
      model.callTree (fuel+116) (.selector 0x29d637e6) before [.word q,.word answer]=
        some (pure (.returned classified [.word flag])) ∧
      (bs=GetterEarly.malformedBytes ↔ flag=1) := by
  obtain ⟨named,bs,nameCall,agrees⟩ := scalarCoherence fuel before q answer n lo hi unit Q A scalar ticks low high bytes N L H rise len sane
  obtain ⟨classified,_,flagCall⟩ := MalformedPublic.scalarSelector (fuel+104) model.core.context before q answer Q A rfl rfl scalar
  refine ⟨named,classified,bs,MalformedPublic.scalarMalformed answer n,nameCall,?_,agrees⟩
  simpa only [defaultCall,ticks] using flagCall
#print axioms scalarCall
#print axioms scalarCoherence
#print axioms scalarPublicCoherence
end Inv45.NameSpec
