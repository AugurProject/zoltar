import Inv45MainNumeric

open SolidCore.Solidity.Source Inv32Division
namespace Inv45.MainNumeric

def unsigned (name : String) := clean (.castOp .uintCast 256 (.var name))
def differenceExpr := op .sub (unsigned "maxValue") (unsigned "minValue")
def sumExpr := Expr.castOp .intCleanup 256 (.castOp .intCleanup 256
  (op .add (unsigned "minValue") (wordVar "scalarValueU")))

private theorem unsignedRead (c : Context) (r : Runtime) (name : String) (v : Int)
    (range : Signed.inRange v) (located : r.lookupLocal? name=some (.int (Signed.word v))) :
    Inv40.Reads c r (unsigned name) (Signed.word v) :=
  Inv08.ReleaseQuote.readClean (uintFromInt (readSignedLocal c r name _ located)
    (Signed.wordFit v range) false) (Signed.wordFit v range)

theorem differenceRead (c : Context) (r : Runtime) (lo hi : Int)
    (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (high : r.lookupLocal? "maxValue"=some (.int (Signed.word hi))) :
    Inv40.Reads {c with checked:=false} r differenceExpr (hi-lo).toNat := by
  let context := {c with checked:=false}
  have distance := Scale.distance lo hi L H rise
  have calculation := Inv32ProductValues.subWord (Signed.word hi) (Signed.word lo)
    (Signed.wordFit hi H) (Signed.wordFit lo L)
  rw [distance.2.2] at calculation
  have raw := Inv08.ReleaseQuote.binary (unsignedRead context r _ _ H high)
    (unsignedRead context r _ _ L low) .sub (by intro h;cases h) (by intro h;cases h) calculation
  exact Inv08.ReleaseQuote.readClean (Inv08.ReleaseQuote.readClean raw distance.2.1) distance.2.1

private theorem wordRep (v : Int) (range : Signed.inRange v) :
    (↑(Signed.word v):Int)=if v<0 then v+↑R else v := by
  obtain ⟨low,high⟩ := range
  unfold Signed.word
  split
  · rw [Int.toNat_of_nonneg (by norm_num [Signed.H,R] at *;omega)]
  · rw [Int.toNat_of_nonneg (by omega)]

theorem word_add (lo : Int) (q : Nat) (L : Signed.inRange lo) (out : Signed.inRange (lo+↑q)) :
    (Signed.word lo+q)%R=Signed.word (lo+↑q) := by
  have left := wordRep lo L
  have right := wordRep (lo+↑q) out
  have fit := Signed.wordFit (lo+↑q) out
  by_cases negative : lo<0 <;> by_cases negativeOut : lo+↑q<0
  · rw [ite_eq_left negative] at left
    rw [ite_eq_left negativeOut] at right
    rw [show Signed.word lo+q=Signed.word (lo+↑q) by omega,Nat.mod_eq_of_lt fit]
  · rw [ite_eq_left negative] at left
    rw [ite_eq_right negativeOut] at right
    rw [show Signed.word lo+q=Signed.word (lo+↑q)+R by omega,Nat.add_mod_right,Nat.mod_eq_of_lt fit]
  · omega
  · rw [ite_eq_right negative] at left
    rw [ite_eq_right negativeOut] at right
    rw [show Signed.word lo+q=Signed.word (lo+↑q) by omega,Nat.mod_eq_of_lt fit]

private theorem intFromWord {c r e v} (read : Inv40.Reads c r e (Signed.word v))
    (range : Signed.inRange v) : Reads c r (.castOp .intCleanup 256 e) (.int (Signed.word v)) := by
  have cleanup : intCleanup? c.checked 256 (.word (Signed.word v))=.ok (.int (Signed.word v)) :=
    Signed.clean c.checked v range
  intro fuel enough
  change e.orderFuel+1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
      rw [Expr.evalFuel,read _ (by omega)]
      simp only [Inv08.Authority.bindPure,cleanup]
      rfl


theorem sumRead (c : Context) (r : Runtime) (lo : Int) (q : Nat)
    (L : Signed.inRange lo) (Q : q<R) (range : Signed.inRange (lo+↑q))
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (value : r.lookupLocal? "scalarValueU"=some (.word q)) :
    Reads {c with checked:=false} r sumExpr (.int (Signed.word (lo+↑q))) := by
  let context := {c with checked:=false}
  have add := Inv32CompareValues.addWord (Signed.word lo) q (Signed.wordFit lo L) Q
  rw [word_add lo q L range] at add
  have unsignedValue := Inv08.ReleaseQuote.readClean (Inv08.localReads context r _ _ value) Q
  have raw := Inv08.ReleaseQuote.binary (unsignedRead context r _ _ L low) unsignedValue
    .add (by intro h;cases h) (by intro h;cases h) add
  have fit := Signed.wordFit (lo+↑q) range
  have cleaned := Inv08.ReleaseQuote.readClean (Inv08.ReleaseQuote.readClean raw fit) fit
  exact intClean (intFromWord cleaned range) range

#print axioms differenceRead
#print axioms sumRead
end Inv45.MainNumeric
