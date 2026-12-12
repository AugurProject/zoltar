import Qst01MalformedSelectors
open SolidCore.Solidity.Source Inv32Division
namespace Inv45.AllWordClassifier

theorem reservedSlice (a : Nat) :
    a &&& reservedMask=((a/2^240)%2^15) <<< 240 := by
  apply Nat.eq_of_testBit_eq
  intro i
  simp only [reservedMask,Nat.testBit_and,Nat.testBit_shiftLeft,Nat.testBit_mod_two_pow,
    Nat.testBit_two_pow_sub_one,← Nat.shiftRight_eq_div_pow,Nat.testBit_shiftRight]
  by_cases h : 240≤i
  · simp [h,show 240+(i-240)=i by omega,Bool.and_comm]
  · simp [h]

theorem wordLayout (a : Nat) :
    a=(a/2^255)*2^255+(a/2^240%2^15)*2^240+firstPart a*2^120+secondPart a := by
  have e1 := Nat.div_div_eq_div_mul a (2^120) (2^120)
  have e2 := Nat.div_div_eq_div_mul a (2^240) (2^15)
  change a/2^120/2^120=a/2^240 at e1
  change a/2^240/2^15=a/2^255 at e2
  unfold firstPart secondPart
  rw [Nat.shiftRight_eq_div_pow]
  omega

theorem reservedClear (a : Nat) (clear : a &&& reservedMask=0) : a/2^240%2^15=0 := by
  rw [reservedSlice,Nat.shiftLeft_eq] at clear
  omega

theorem canonicalInvalid (a : Nat) (clear : a &&& reservedMask=0) (high : a >>> 255=0)
    (well : invalidMalformedValue a=0) : a=0 := by
  have parts : firstPart a=0 ∧ secondPart a=0 := by
    unfold invalidMalformedValue at well
    split at well
    · assumption
    · cases well
  have layout := wordLayout a
  have reserved := reservedClear a clear
  rw [Nat.shiftRight_eq_div_pow] at high
  rw [high,reserved,parts.1,parts.2] at layout
  simpa using layout

theorem canonicalTick (a n : Nat) (fit : a<R) (clear : a &&& reservedMask=0)
    (high : a >>> 255≠0) (well : malformedValue a n=0) :
    0<n ∧ secondPart a≤n ∧ a=Inv45.Answer.encode n (secondPart a) := by
  have good : ¬(n=0 ∨ firstPart a+secondPart a≠n) := by
    unfold malformedValue at well
    split at well
    · cases well
    · assumption
  have positive : 0<n := by omega
  have sum : firstPart a+secondPart a=n := by omega
  have bound : a/2^255<2 := by
    change a<2^256 at fit
    omega
  rw [Nat.shiftRight_eq_div_pow] at high
  have flag : a/2^255=1 := by omega
  have layout := wordLayout a
  rw [flag,reservedClear a clear] at layout
  have second : secondPart a≤n := by omega
  have first : n-secondPart a=firstPart a := by omega
  refine ⟨positive,second,?_⟩
  unfold Inv45.Answer.encode
  rw [first]
  simpa [Inv45.Answer.radix] using layout
theorem acceptedCases (a n : Nat) (fit : a<R) (well : Inv45.MalformedPublic.scalarMalformed a n=0) :
    a=0 ∨ (0<n ∧ secondPart a≤n ∧ a=Inv45.Answer.encode n (secondPart a)) := by
  by_cases clear : a &&& reservedMask=0
  · by_cases high : a >>> 255=0
    · have h : invalidMalformedValue a=0 := by
        simpa only [Inv45.MalformedPublic.scalarMalformed,ite_eq_left clear,ite_eq_left high] using well
      exact .inl (canonicalInvalid a clear high h)
    · have h : malformedValue a n=0 := by
        simpa only [Inv45.MalformedPublic.scalarMalformed,ite_eq_left clear,ite_eq_right high] using well
      exact .inr (canonicalTick a n fit clear high h)
  · simp only [Inv45.MalformedPublic.scalarMalformed,ite_eq_right clear] at well
    cases well

theorem scalarBoolean (a n : Nat) : Inv45.MalformedPublic.scalarMalformed a n=0 ∨
    Inv45.MalformedPublic.scalarMalformed a n=1 := by
  unfold Inv45.MalformedPublic.scalarMalformed invalidMalformedValue malformedValue
  split
  · split <;> split <;> first | exact .inl rfl | exact .inr rfl
  · exact .inr rfl

theorem zeroTicks (a : Nat) (fit : a<R) :
    Inv45.MalformedPublic.scalarMalformed a 0=(if a=0 then 0 else 1) := by
  by_cases zero : a=0
  · subst a
    rfl
  · rw [ite_eq_right zero]
    have no : Inv45.MalformedPublic.scalarMalformed a 0≠0 := by
      intro well
      rcases acceptedCases a 0 fit well with same|⟨positive,_,_⟩
      · exact zero same
      · omega
    rcases scalarBoolean a 0 with same|same
    · exact (no same).elim
    · exact same
#print axioms canonicalInvalid
#print axioms canonicalTick
#print axioms acceptedCases
#print axioms zeroTicks
end Inv45.AllWordClassifier
