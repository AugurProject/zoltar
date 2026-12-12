import Inv45ScalarBytes
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Scalar
open Bytes
theorem nonzero {c r e v} (rd : Inv40.Reads c r (e : Pattern Source.Expr).value v) (fit : v<R) :
    Inv40.Reads c r (neZero e).value (if v=0 then 0 else 1) := by
  apply Inv08.ReleaseQuote.binary rd (Inv08.Authority.literal c r 0 (by decide)) .ne
    (by intro h;cases h) (by intro h;cases h)
  change Except.ok (Value.word (boolWord (!(wordEq v 0))))=_
  have N : Shared.norm v=v := Nat.mod_eq_of_lt fit
  by_cases zero : v=0
  · subst v;rfl
  · simp [wordEq,N,zero,boolWord,show Shared.norm 0=0 from rfl]
theorem appendUnit (fuel : Nat) (c : Context) (r : Runtime) (labId uniId : Nat) (lab unit : List Nat)
    (label : r.loadMemory? labId=some (.bytes lab)) (lBound : labId<r.nextMemory)
    (labelSane : ∀v∈lab,v<256) (unitSane : ∀v∈unit,v<256) (len : unit.length<R)
    (unitRef : Ref r "unit" uniId unit) :
    ∃z id, Retains r z ∧ id<z.nextMemory ∧ z.loadMemory? id=some (.bytes (lab++Text.unitBytes unit)) ∧
      Stmt.eval (fuel+2) model.core.table c (r.declareLocal "label" (.memoryRef labId)) withUnit.value=
        pure (.normal ((localsOf z r).declareLocal "label" (.memoryRef id))) := by
  let s := r.declareLocal "label" (.memoryRef labId)
  have u : Ref s "unit" uniId unit := ⟨(lookupDecl _ _ _ _ (by decide)).trans unitRef.pointer,unitRef.cell⟩
  have labelR : Ref s "label" labId lab := ⟨declarePtr _ _ _,label⟩
  have condition := nonzero (e:=size "unit") (Inv08.ReleaseQuote.readClean (Bytes.length c s _ _ _ u) len) len
  by_cases zero : unit=[]
  · rw [show unit.length=0 by simp [zero],ite_eq_left rfl] at condition
    have sk := MulDiv.branchFalse (fuel+1) model.core.table c s addUnit Stmt_skip _ condition
    refine ⟨r,labId,unchanged _,lBound,by simpa [zero,Text.unitBytes] using label,sk.trans ?_⟩
    rw [show Stmt_skip.value=Stmt.skip from rfl,Stmt.eval];rfl
  · rw [ite_eq_right (by simpa using zero)] at condition
    let bs := lab++32::unit
    let a := allocate s bs
    let done := (localsOf a r).declareLocal "label" (.memoryRef s.nextMemory)
    have parts : ByteParts c s [varP "label",Decimal.bytesLiteral [32],varP "unit"] [lab,[32],unit] :=
      .cons (val _ _ _ _ _ labelR) labelSane (.cons (literalBytes _ _ _ (by decide)) (by decide) (.cons (val _ _ _ _ _ u) unitSane .nil))
    have raw : (allocate s [lab,[32],unit].flatten).assignLocalRaw? "label" (.memoryRef s.nextMemory)=some done := by
      have H : [lab,[32],unit].flatten=bs := by simp [bs]
      rw [H];exact reassignTop (localsOf a r) _ labId _
    have exec := assignPack fuel model.core.table "label" labId done parts labelR.pointer raw
    have br := Inv32Blocks.branch (fuel+1) model.core.table c s _ addUnit.value .skip true (condition _ (by decide))
    refine ⟨a,s.nextMemory,⟨rfl,Nat.le_succ _,(allocated s _).memory⟩,Nat.lt_succ_self _,?_,br.trans exec⟩
    simpa [Text.unitBytes,zero,bs] using! load s s.nextMemory bs
end Inv45.Scalar
