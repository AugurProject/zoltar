import Inv08MainInitializeWrites
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainInitialize
open MainExpiry MainPreview

theorem nonzeroWord (checked : Bool) (value : Nat) (fit : value<R) (positive : 0<value) :
    Source.BinaryOp.apply checked .ne (.word value) (.word 0)=.ok (.word 1) := by
  change (Except.ok (ε:=RevertData) (Value.word (boolWord (!wordEq value 0))))=_
  simp [wordEq,boolWord,show Shared.norm value=value from Nat.mod_eq_of_lt fit,show Shared.norm 0=0 from rfl,Nat.ne_of_gt positive]

theorem positiveGuard (n : Nat) (c : Context) (r : Runtime) (dp dr : Nat)
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr)
    (P : r.lookupLocal? "purchaseFeePeriod"=some (.word dp))
    (R : r.lookupLocal? "resolutionFeePeriod"=some (.word dr)) :
    Stmt.eval (n+1) model.core.table c r positiveCheck.value=pure (.normal r) := by
  have zero := MainClone.castBits (MainClone.literal c r 0 (by decide)) 48 (by decide) (by decide) (by decide)
  have purchase := ReleaseQuote.binary (MainExpiry.local48 c r "purchaseFeePeriod" dp pf P) zero .ne
    (by intro h;cases h) (by intro h;cases h) (nonzeroWord c.checked dp (lt_trans pf (by decide)) pp)
  have resolution := ReleaseQuote.binary (MainExpiry.local48 c r "resolutionFeePeriod" dr rf R) zero .ne
    (by intro h;cases h) (by intro h;cases h) (nonzeroWord c.checked dr (lt_trans rf (by decide)) rp)
  exact Inv32QuoteGuard.requireEval n _ _ _ _ true "Invalid fee duration"
    (MainClone.andTrue purchase resolution _ (Nat.le_succ _))

theorem emptyGuard (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields) (fresh : durationAt r.state 1=0) :
    Stmt.eval (n+2) model.core.table c r emptyCheck.value=pure (.normal r) := by
  let named := r.pushScope.declareLocal "#read486" (.word 0)
  have read := durationRead c r.pushScope fields
  change Inv40.Reads c r.pushScope durationExpr.value (durationAt r.state 1) at read
  rw [fresh] at read
  have cleaned := MainExpiry.cleaned read (by decide)
  have D := Inv32Hoist.declEval n model.core.table c r.pushScope "#read486" .uint256 _ 0
    (cleaned _ (Nat.le_succ _)) rfl
  have zero := MainClone.castBits (MainClone.literal c named 0 (by decide)) 48 (by decide) (by decide) (by decide)
  have condition := ReleaseQuote.binary (MainExpiry.local48 c named "#read486" 0 (by decide)
    (by simp [named,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.pushScope,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?]))
    zero .eq (by intro h;cases h) (by intro h;cases h)
    (Inv32WideGuards.eqWord c.checked 0 0 (by decide) (by decide))
  simp only at condition
  have G := Inv32QuoteGuard.requireEval n model.core.table c named _ true "Fee streams initialized"
    (condition _ (Nat.le_succ _))
  exact Inv32Hoist.block (n+1) model.core.table c r named _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ D).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] G).trans (by rw [Stmt.evalList])))

end Inv08.MainInitialize
