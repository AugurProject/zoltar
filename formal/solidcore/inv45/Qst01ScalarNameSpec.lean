import Qst01GetterEarlySelectors
import Inv45Specification
open SolidCore.Solidity.Source Inv32Division
namespace Inv45.NameSpec
open GetterEarly

theorem labelNotMalformed (v : Int) (unit : List Nat) (n : Nat) (tick : Option Nat) :
    Text.label v unit n tick≠malformedBytes := by
  intro same
  have header := congrArg (List.takeWhile (· != 32)) same
  rw [Text.header] at header
  change Text.signed v=malformedBytes at header
  by_cases negative : v<0
  · simp only [Text.signed,ite_eq_left negative] at header
    have first := (List.cons.inj header).1
    cases first
  · simp only [Text.signed,ite_eq_right negative] at header
    have mem : 77∈Text.numeric v.natAbs := by
      rw [header]
      exact List.mem_cons_self
    have allowed := Text.allowed v.natAbs 77 mem
    omega

def scalarBytes (lo hi : Int) (unit : List Nat) (n answer : Nat) :=
  if MalformedPublic.scalarMalformed answer n=1 then malformedBytes
  else if answer=0 then invalidBytes
  else Public.labelFor lo hi unit n (AllWordClassifier.secondPart answer)

theorem malformedExactly (lo hi : Int) (unit : List Nat) (n answer : Nat) :
    scalarBytes lo hi unit n answer=malformedBytes ↔ MalformedPublic.scalarMalformed answer n=1 := by
  by_cases bad : MalformedPublic.scalarMalformed answer n=1
  · simp [scalarBytes,bad]
  · rw [scalarBytes,ite_eq_right bad]
    constructor
    · intro same
      by_cases zero : answer=0
      · rw [ite_eq_left zero] at same
        cases same
      · rw [ite_eq_right zero] at same
        exact (labelNotMalformed _ unit n _ same).elim
    · intro same
      exact (bad same).elim
#print axioms labelNotMalformed
#print axioms malformedExactly
end Inv45.NameSpec
