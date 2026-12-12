import Inv45MainClassifierReads
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.AllWordClassifier
open MainClassifier
abbrev reservedMask : Nat := (2^15-1) <<< 240
def firstPart (a : Nat) := (a >>> 120)%2^120
def secondPart (a : Nat) := a%2^120
private theorem neZero (checked : Bool) (x : Nat) (fit : x<R) :
    BinaryOp.apply checked .ne (.word x) (.word 0)=.ok (.word (if x=0 then 0 else 1)) := by
  change .ok (.word (boolWord (!wordEq x 0)))=(_ : Except RevertData Value)
  have norm : Shared.norm x=x := Nat.mod_eq_of_lt fit
  by_cases zero : x=0 <;> simp [wordEq,boolWord,norm,zero,show Shared.norm 0=0 from rfl]

theorem reservedWord (c : Context) (r : Runtime) (a : Nat) (fit : a<R)
    (look : r.lookupLocal? "answer"=some (.word a)) :
    Inv40.Reads c r reservedExpr.value (if a &&& reservedMask=0 then 0 else 1) := by
  have maskFit : reservedMask<R := by decide
  have bitsFit : a &&& reservedMask<R := lt_of_le_of_lt (Nat.and_le_left ..) fit
  have bits := Inv08.ReleaseQuote.binary (MulDiv.wordVar c r "answer" a fit look) (maskRead c r)
    .bitAnd (by intro h;cases h) (by intro h;cases h) (andValue c.checked a reservedMask fit maskFit)
  exact Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean bits bitsFit)
    (Inv08.Authority.literal c r 0 (by decide)) .ne
    (by intro h;cases h) (by intro h;cases h) (neZero c.checked _ bitsFit)

theorem invalidWord (c : Context) (r : Runtime) (a : Nat) (fit : a<R)
    (look : r.lookupLocal? "answer"=some (.word a)) :
    Inv40.Reads c r flag.value (if a >>> 255=0 then 1 else 0) := by
  have shifted := shrRead (c:=c) (e:=varP "answer") (Inv08.localReads c r _ _ look) fit (by decide : 255<256)
  have bound := shiftedFits a 255 fit
  exact Inv08.ReleaseQuote.binary (Inv08.ReleaseQuote.readClean shifted bound)
    (Inv08.Authority.literal c r 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked _ _ bound (by decide))

theorem firstWord (c : Context) (r : Runtime) (a : Nat) (fit : a<R)
    (look : r.lookupLocal? "answer"=some (.word a)) :
    Inv40.Reads c r firstP.value (firstPart a) := by
  have shifted := shrRead (c:=c) (e:=varP "answer") (Inv08.localReads c r _ _ look) fit (by decide : 120<256)
  have bound := shiftedFits a 120 fit
  exact cast120Read (e:=clean (shr (varP "answer") (num 120))) (Inv08.ReleaseQuote.readClean shifted bound) bound

theorem secondWord (c : Context) (r : Runtime) (a : Nat) (fit : a<R)
    (look : r.lookupLocal? "answer"=some (.word a)) :
    Inv40.Reads c r secondP.value (secondPart a) :=
  cast120Read (e:=wvar "answer") (MulDiv.wordVar c r _ _ fit look) fit

theorem partSumFits (a : Nat) : firstPart a+secondPart a<R := by
  have first : firstPart a<2^120 := Nat.mod_lt _ (by decide)
  have second : secondPart a<2^120 := Nat.mod_lt _ (by decide)
  have room : 2*2^120<R := by decide
  omega
end Inv45.AllWordClassifier
