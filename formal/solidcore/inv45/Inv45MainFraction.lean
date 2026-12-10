import Inv45MainFormatterShape
import Inv45MainTrimFrames
import Inv45MainTrimText
import Inv45MainPadHoist
import Inv45FormatterText

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainFormat
open Bytes Format

theorem fractionRun (fuel : Nat) (c : Context) (r : Runtime) (q : Nat) (whole : List Nat) (intId : Nat) (negative : Bool)
    (positive : 0<q) (qBound : q<Text.base) (qLoc : r.lookupLocal? "fractionalPart"=some (.word q))
    (width : r.lookupLocal? "decimals"=some (.word 18))
    (W : Ref r "integerString" intId whole) (intBound : intId<r.nextMemory) (wholeSane : ∀v∈whole,v<256)
    (signBit : r.lookupLocal? "isNegative"=some (.word (if negative then 1 else 0))) (cap : c.memoryAllocationLimit?=none) :
    let signed := whole++46::Text.strip (Text.pad (Decimal.decimal q))
    ∃after out, Retains r after ∧ Decimal.Holds after (if negative then 45::signed else signed) out ∧
      Stmt.evalList (fuel+90) model.core.table c r (fraction.map Pattern.value)=pure (.returned after [out]) := by
  let t := model.core.table
  let w := (MainTrim.trim 18 q).1
  let f := (MainTrim.trim 18 q).2
  have normalized := MainTrim.normalized 18 q positive qBound
  change w≤18 ∧ 0<f ∧ f<10^w ∧ f%10≠0 ∧ q=f*10^(18-w) at normalized
  obtain ⟨wBound,fPos,fFit,_,restore⟩ := normalized
  have fSmall : f≤q := by
    have power : 1≤10^(18-w) := Nat.one_le_of_lt (Nat.pow_pos (by decide))
    calc f = f*1 := (Nat.mul_one _).symm
         _ ≤ f*10^(18-w) := Nat.mul_le_mul_left _ power
         _ = q := restore.symm
  have qword : q<R := lt_trans qBound (by decide : Text.base<R)
  have fWord : f<R := lt_of_le_of_lt fSmall qword
  let digits := Decimal.decimal f
  let paddedBytes := Pad.Width.paddedWidth w digits
  have digitsSmall : digits.length≤w := by
    dsimp [digits]
    rw [Decimal.decimal,ite_eq_right fPos.ne']
    simpa only [List.length_reverse] using Decimal.lengthBound f fFit
  have digitsSane : ∀v∈digits,v<256 := by
    intro v member
    have := Decimal.decimalDigits member
    omega
  have padSane : ∀v∈paddedBytes,v<256 := by
    intro v member
    rcases List.mem_append.mp member with zero|digit
    · have := List.eq_of_mem_replicate zero
      omega
    · exact digitsSane v digit
  have bridge : paddedBytes=Text.strip (Text.pad (Decimal.decimal q)) := by
    have proof := trimMatches 18 q positive qBound
    cases pair : MainTrim.trim 18 q with
    | mk widthValue fraction =>
        rw [pair] at proof
        simpa [padded,Pad.Width.paddedWidth,Text.pad,paddedBytes,digits,w,f,pair] using proof.2.2.2.2
  let begin := r.declareLocal "width" (.word 18)
  have declareWidth := Add.declareWord (fuel+89) t "width" (MulDiv.wordVar c r _ 18 (by decide) width)
  obtain ⟨looped,loopRun,localOnly,finalQ,finalW,others⟩ := MainTrimFrames.run (fuel+68) t c begin 18 q
    positive qBound qword (by decide) ((lookupDecl r _ _ _ (by decide)).trans qLoc) (lookupHere r _ _)
  have whileRun : Stmt.eval (fuel+90) t c begin MainTrim.loop=pure (.normal looped) := by
    rw [show fuel+90=(fuel+68+18+3)+1 by omega,show MainTrim.loop=Stmt.whileLoop MainTrim.test MainTrim.work from rfl,Stmt.eval]
    exact loopRun
  have keepLoop : Retains r looped := by
    obtain ⟨locals,rfl⟩ := localOnly
    exact ⟨rfl,le_refl _,fun _ _ => rfl⟩
  have untouched (name : String) (notQ : name≠"fractionalPart") (notW : name≠"width") :
      looped.lookupLocal? name=r.lookupLocal? name :=
    (others name notQ notW).trans (lookupDecl r _ _ _ notW)
  have integer : Ref looped "integerString" intId whole :=
    ⟨(untouched _ (by decide) (by decide)).trans W.pointer,(keepLoop.memory _ intBound).trans W.cell⟩
  let a := looped.declareLocal "_sol_hoist_3" (.memoryRef intId)
  have aliasWhole := aliasExec (fuel+89) t c looped "_sol_hoist_3" "integerString" intId integer.pointer
  let dotId := a.nextMemory
  let heapB := allocate a [46]
  let b := heapB.declareLocal "_sol_hoist_2" (.memoryRef dotId)
  have literal := literalDecl (fuel+89) t c a "_sol_hoist_2" [46] (by decide)
  have keepA : Retains r a := ⟨keepLoop.state,keepLoop.next,keepLoop.memory⟩
  have keepB : Retains r b := Bytes.trans keepA ⟨(allocated a [46]).state,(allocated a [46]).next,(allocated a [46]).memory⟩
  have bLookup (name : String) (notDot : name≠"_sol_hoist_2") (notWhole : name≠"_sol_hoist_3") :
      b.lookupLocal? name=looped.lookupLocal? name :=
    (lookupDecl heapB _ _ _ notDot).trans (lookupDecl looped _ _ _ notWhole)
  let heapC := allocate b []
  let c0 := heapC.declareLocal temp0 (.memoryRef b.nextMemory)
  have blank0 := Bytes.blank (fuel+89) t c b temp0
  have fracHere : c0.lookupLocal? "fractionalPart"=some (.word f) :=
    (lookupDecl heapC _ _ _ (by decide)).trans ((bLookup _ (by decide) (by decide)).trans finalQ)
  obtain ⟨decRuntime,decId,keepDec,decBound,decCell,decimalRun⟩ := fetchDecimal (fuel+2) c heapC "fractionalPart"
    b.nextMemory f fracHere fWord cap
  let d := (localsOf decRuntime heapC).declareLocal temp0 (.memoryRef decId)
  have dLookup (name : String) (notTemp : name≠temp0) : d.lookupLocal? name=b.lookupLocal? name :=
    lookupDecl (localsOf decRuntime heapC) _ _ _ notTemp
  have keepBD : Retains b d := Bytes.trans (allocated b []) ⟨keepDec.state,keepDec.next,keepDec.memory⟩
  let heapE := allocate d []
  let e := heapE.declareLocal temp1 (.memoryRef d.nextMemory)
  have blank1 := Bytes.blank (fuel+89) t c d temp1
  have digitRef : Ref e temp0 decId digits :=
    ⟨(lookupDecl heapE _ _ _ (by decide)).trans (lookupHere (localsOf decRuntime heapC) _ _),
      ((allocated d []).memory decId decBound).trans decCell⟩
  have widthHere : e.lookupLocal? "width"=some (.word w) :=
    (lookupDecl heapE _ _ _ (by decide)).trans ((dLookup _ (by decide)).trans
      ((bLookup _ (by decide) (by decide)).trans finalW))
  obtain ⟨padRuntime,padId,keepPad,padBound,padCell,padRun⟩ := fetchPadded (fuel+59) w wBound c heapE
    d.nextMemory decId digits digitRef widthHere digitsSmall digitsSane (lt_of_lt_of_le decBound (allocated d []).next) cap
  let z := (localsOf padRuntime heapE).declareLocal temp1 (.memoryRef padId)
  have zLookup (name : String) (notFirst : name≠temp1) (notZero : name≠temp0) :
      z.lookupLocal? name=b.lookupLocal? name :=
    (lookupDecl (localsOf padRuntime heapE) _ _ _ notFirst).trans (dLookup _ notZero)
  have keepBZ : Retains b z := Bytes.trans keepBD (Bytes.trans (allocated d []) ⟨keepPad.state,keepPad.next,keepPad.memory⟩)
  have keepZ : Retains r z := Bytes.trans keepB keepBZ
  have wholeRef : Ref z "_sol_hoist_3" intId whole :=
    ⟨(zLookup _ (by decide) (by decide)).trans ((lookupDecl heapB _ _ _ (by decide)).trans
      (lookupHere looped _ _)),(keepZ.memory _ intBound).trans W.cell⟩
  have dotRef : Ref z "_sol_hoist_2" dotId [46] :=
    ⟨(zLookup _ (by decide) (by decide)).trans (lookupHere heapB _ _),
      (keepBZ.memory dotId (Nat.lt_succ_self _)).trans (load a dotId [46])⟩
  have paddedRef : Ref z temp1 padId paddedBytes := ⟨lookupHere (localsOf padRuntime heapE) _ _,padCell⟩
  let value := whole++46::Text.strip (Text.pad (Decimal.decimal q))
  let expressions := [varP "_sol_hoist_3",varP "_sol_hoist_2",varP temp1]
  have parts : ByteParts c z expressions [whole,[46],paddedBytes] :=
    .cons (val _ _ _ _ _ wholeRef) wholeSane (.cons (val _ _ _ _ _ dotRef) (by decide)
      (.cons (val _ _ _ _ _ paddedRef) padSane .nil))
  have packed := preparePacked (fuel+89) t "result" parts
  have flatten : [whole,[46],paddedBytes].flatten=value := by simp [value,bridge]
  rw [flatten] at packed
  let outRuntime := (allocate z value).declareLocal "result" (.memoryRef z.nextMemory)
  have resultRef : Ref outRuntime "result" z.nextMemory value := ⟨lookupHere _ _ _,load z _ _⟩
  have negativeHere : outRuntime.lookupLocal? "isNegative"=some (.word (if negative then 1 else 0)) :=
    (lookupDecl (allocate z value) _ _ _ (by decide)).trans ((zLookup _ (by decide) (by decide)).trans
      ((bLookup _ (by decide) (by decide)).trans ((untouched _ (by decide) (by decide)).trans signBit)))
  have valueSane : ∀v∈value,v<256 := by
    intro v member
    rcases List.mem_append.mp member with integer|rest
    · exact wholeSane v integer
    · rcases List.mem_cons.mp rest with dot|fraction
      · omega
      · exact padSane v (bridge.symm ▸ fraction)
  obtain ⟨out,holds,signRun⟩ := signReturn (fuel+88) t c outRuntime "result" negative value z.nextMemory
    resultRef (Nat.lt_succ_self _) valueSane negativeHere
  refine ⟨outRuntime,out,Bytes.trans keepZ ⟨(allocated z value).state,(allocated z value).next,(allocated z value).memory⟩,holds,?_⟩
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ declareWidth).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ whileRun).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ aliasWhole).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ literal).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ blank0).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ decimalRun).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ blank1).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ padRun).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ packed).trans
  exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ signRun

#print axioms fractionRun
end Inv45.MainFormat
