import Qst01ClassifierWords
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.AllWordClassifier
open MainClassifier
/-- Source short-circuit evaluation, including its unchanged runtime. -/
theorem boolOrRead {c r e g x y} (left : Inv40.Reads c r e x) (right : Inv40.Reads c r g y)
    (X : x<R) (Y : y<R) :
    Inv40.Reads c r (.binary .boolOr e g) (if wordTruthy x then 1 else boolWord (wordTruthy y)) := by
  have nx : Shared.norm x=x := Nat.mod_eq_of_lt X
  have ny : Shared.norm y=y := Nat.mod_eq_of_lt Y
  intro fuel enough
  change e.orderFuel+g.orderFuel+1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    rw [Expr.evalFuel,left fuel (by omega)]
    simp only [Inv08.Authority.bindPure,Inv08.Authority.liftPure,Value.expectWord,nx]
    change (if wordTruthy x then pure (.word 1,r) else
      (do let (v,z) ← Expr.evalFuel fuel c r g
          let w ← liftM v.expectWord
          pure (Value.word (boolWord (wordTruthy w)),z)))=_
    cases wordTruthy x
    · rw [right fuel (by omega)]
      simp [Value.expectWord,ny,Inv08.Authority.bindPure,Inv08.Authority.liftPure]
    · rfl

theorem neWords (checked : Bool) (x y : Nat) (X : x<R) (Y : y<R) :
    BinaryOp.apply checked .ne (.word x) (.word y)=.ok (.word (if x=y then 0 else 1)) := by
  change .ok (.word (boolWord (!wordEq x y)))=(_ : Except RevertData Value)
  have nx : Shared.norm x=x := Nat.mod_eq_of_lt X
  have ny : Shared.norm y=y := Nat.mod_eq_of_lt Y
  by_cases same : x=y <;> simp [wordEq,boolWord,nx,ny,same]

theorem sumWord (c : Context) (r : Runtime) (a : Nat)
    (first : r.lookupLocal? "firstPart"=some (.word (firstPart a)))
    (second : r.lookupLocal? "secondPart"=some (.word (secondPart a))) :
    Inv40.Reads c r sumP.value (firstPart a+secondPart a) := by
  have F : firstPart a<R := lt_of_le_of_lt (Nat.le_add_right ..) (partSumFits a)
  have S : secondPart a<R := lt_of_le_of_lt (Nat.le_add_left ..) (partSumFits a)
  have left := Inv08.Authority.castBits (Inv08.localReads c r _ _ first) 256 (by decide) (by decide) F
  have right := MulDiv.wordVar c r _ _ S second
  have sum := Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean left F) right .add
    (by intro h;cases h) (by intro h;cases h) (Inv40.addWords c.checked _ _ (partSumFits a))
  exact Inv08.Authority.double sum (partSumFits a)

def malformedValue (a n : Nat) := if n=0 ∨ firstPart a+secondPart a≠n then 1 else 0

theorem malformedWord (c : Context) (r : Runtime) (a n : Nat) (N : n<R)
    (first : r.lookupLocal? "firstPart"=some (.word (firstPart a)))
    (second : r.lookupLocal? "secondPart"=some (.word (secondPart a)))
    (ticks : r.lookupLocal? "numTicks"=some (.word n)) :
    Inv40.Reads c r malformedP.value (malformedValue a n) := by
  have word := MulDiv.wordVar c r _ _ N ticks
  have left := Inv08.ReleaseQuote.binary word (Inv08.Authority.literal c r 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked n 0 N (by decide))
  have right := Inv08.ReleaseQuote.binary (sumWord c r a first second) word .ne
    (by intro h;cases h) (by intro h;cases h) (neWords c.checked _ n (partSumFits a) N)
  have result := boolOrRead left right (by split <;> decide) (by split <;> decide)
  change Inv40.Reads c r (.binary .boolOr
    (.binary .eq (wvar "numTicks").value (.word 0))
    (.binary .ne sumP.value (wvar "numTicks").value)) (malformedValue a n)
  by_cases zero : n=0
  · subst n
    exact result
  · by_cases equal : firstPart a+secondPart a=n
    · rw [ite_eq_right zero,ite_eq_left equal] at result
      have m : malformedValue a n=0 := by simp [malformedValue,zero,equal]
      rw [m]
      exact result
    · rw [ite_eq_right zero,ite_eq_right equal] at result
      have m : malformedValue a n=1 := by simp [malformedValue,equal]
      rw [m]
      exact result

end Inv45.AllWordClassifier
