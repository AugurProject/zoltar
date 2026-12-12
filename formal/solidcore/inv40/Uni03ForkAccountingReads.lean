import Uni03ForkAccountingShape
import Inv08ReleaseQuote
import Inv08GenericReads
import Inv32Compound
import Inv32QuoteExpr
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni03

theorem wordRead (c : Context) (r : Runtime) (name : String) (value : Nat) (fit : value<R)
    (look : r.lookupLocal? name=some (.word value)) : Inv40.Reads c r (wvar name).value value :=
  Inv08.ReleaseQuote.readClean (Inv08.localReads c r name value look) fit

theorem twiceRead {c r p x} (read : Inv40.Reads c r (p : Pattern Source.Expr).value x) (fit : x<R) :
    Inv40.Reads c r (twice p).value x :=
  Inv08.ReleaseQuote.readClean (Inv08.ReleaseQuote.readClean read fit) fit

theorem divisorRead (c : Context) (r : Runtime) (d : Nat)
    (stored : r.loadImmutableField c "forkBurnDivisor"=pure (.word d)) : Inv40.Reads c r burnDivisor.value d := by
  intro fuel enough
  change 1≤fuel at enough
  cases fuel with
  | zero => omega
  | succ fuel =>
    change Expr.evalFuel (fuel+1) c r (.immutable "forkBurnDivisor")=_
    rw [Expr.evalFuel]
    change (do let value ← liftM (r.loadImmutableField c "forkBurnDivisor");pure (value,r))=_
    rw [stored]
    rfl

theorem creditRead (c : Context) (r : Runtime) (threshold d : Nat) (T : threshold<R) (D : d<R) (positive : 0<d)
    (look : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (stored : r.loadImmutableField c "forkBurnDivisor"=pure (.word d)) :
    Inv40.Reads c r creditExpr.value (credit threshold d) := by
  have t := wordRead c r "forkThresholdAttoRep" threshold T look
  have denom := Inv08.ReleaseQuote.readClean (divisorRead c r d stored) D
  have divided := Inv08.ReleaseQuote.binary t denom .div (by intro h;cases h) (by intro h;cases h)
    (Inv32Eval.divideWords c.checked threshold d T D positive)
  have fit : threshold/d<R := lt_of_le_of_lt (Nat.div_le_self ..) T
  have quotient := twiceRead (p:=Expr_binary BinaryOp_div (wvar "forkThresholdAttoRep") (clean burnDivisor)) divided fit
  have sub := Inv08.ReleaseQuote.binary t quotient .sub (by intro h;cases h) (by intro h;cases h)
    (Inv32QuoteExpr.subWord c.checked threshold (threshold/d) T fit (Nat.div_le_self ..))
  exact twiceRead (p:=Expr_binary BinaryOp_sub (wvar "forkThresholdAttoRep")
    (twice (Expr_binary BinaryOp_div (wvar "forkThresholdAttoRep") (clean burnDivisor)))) sub (creditFits threshold d T)

theorem snapshotRead (c : Context) (r : Runtime) (supply threshold d : Nat) (S : supply<R) (enough : threshold≤supply)
    (lookS : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word (supply-threshold)))
    (lookM : r.lookupLocal? "migrationRepBalanceAttoRep"=some (.word (credit threshold d))) :
    Inv40.Reads c r snapshotExpr.value (snapshot supply threshold d) := by
  have fitS : supply-threshold<R := lt_of_le_of_lt (Nat.sub_le ..) S
  have fitT : threshold<R := lt_of_le_of_lt enough S
  have left := wordRead c r "theoreticalSupplyAttoRep" (supply-threshold) fitS lookS
  have right := wordRead c r "migrationRepBalanceAttoRep" (credit threshold d) (creditFits threshold d fitT) lookM
  have fit := snapshotFits supply threshold d S enough
  have sum := Inv08.ReleaseQuote.binary left right .add (by intro h;cases h) (by intro h;cases h)
    (Inv40.addWords c.checked _ _ fit)
  exact twiceRead (p:=Expr_binary BinaryOp_add (wvar "theoreticalSupplyAttoRep") (wvar "migrationRepBalanceAttoRep")) sum fit

theorem lowerStatement (fuel : Nat) (c : Context) (r next : Runtime) (supply threshold : Nat)
    (S : supply<R) (enough : threshold≤supply)
    (lookS : r.lookupLocal? "theoreticalSupplyAttoRep"=some (.word supply))
    (lookT : r.lookupLocal? "forkThresholdAttoRep"=some (.word threshold))
    (store : r.assignLocal? "theoreticalSupplyAttoRep" (.word (supply-threshold))=some next) :
    Stmt.eval (fuel+1) model.core.table c r lowerSupply.value=pure (.normal next) := by
  have T : threshold<R := lt_of_le_of_lt enough S
  have fit : supply-threshold<R := lt_of_le_of_lt (Nat.sub_le ..) S
  have ev := Inv32Compound.expr 2 .sub c r next "theoreticalSupplyAttoRep" supply threshold (supply-threshold)
    (.var "forkThresholdAttoRep") lookS (Inv32Guards.readWord 2 c r _ _ lookT)
    (Inv32QuoteExpr.subWord c.checked supply threshold S T enough) fit store
  have ex : Expr.eval c r (.assignment (some .sub) (some (.uint 256)) (.var "theoreticalSupplyAttoRep")
      (.var "forkThresholdAttoRep"))=pure (.word (supply-threshold),next) := ev
  change Stmt.eval _ _ _ _ (.exprStmt (.assignment (some .sub) (some (.uint 256))
    (.var "theoreticalSupplyAttoRep") (.var "forkThresholdAttoRep")))=_
  rw [Stmt.eval]
  dsimp only
  rw [ex]
  rfl
#print axioms creditRead
#print axioms snapshotRead
end Uni03
