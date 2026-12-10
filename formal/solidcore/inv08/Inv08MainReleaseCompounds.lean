import Inv08MainReleaseWrites
import Inv08MainReleaseShape
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

private theorem exprStatement (n : Nat) (t : FunctionTable) (c : Context) (r post : Runtime) (expr : Expr) (value : Nat)
    (eval : expr.eval c r=pure (.word value,post)) :
    Stmt.eval (n+1) t c r (.exprStmt expr)=pure (.normal post) := by
  rw [Stmt.eval]
  dsimp only
  rw [eval]
  rfl

theorem incrementRead (c : Context) (r : Runtime) (base amount : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localAmount : r.lookupLocal? "ethAmount"=some (.word amount)) (fit : amount<R)
    (bound : cursorAt r.state base+amount*durationAt r.state base<R) :
    Inv40.Reads c r increment.value (amount*durationAt r.state base) := by
  have product := lt_of_le_of_lt (Nat.le_add_left _ _) bound
  have durationRead := readMember c r base 0 _ (by decide) pointer (loadDuration c r base)
  have mul := ReleaseQuote.binary (ReleaseQuote.readClean (localReads c r "ethAmount" amount localAmount) fit)
    (ReleaseQuote.readClean durationRead (durationWord _ _)) .mul (by intro h;cases h) (by intro h;cases h)
    (Inv03.Expressions.mulWord c.checked _ _ fit (durationWord _ _) product)
  exact ReleaseQuote.readClean (ReleaseQuote.readClean mul product) product

theorem creditRuns (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (base amount : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localAmount : r.lookupLocal? "ethAmount"=some (.word amount)) (fit : amount<R)
    (bound : cursorAt r.state base+amount*durationAt r.state base<R) :
    credit.value.eval (n+1) t c r=pure (.normal {r with state:=creditState r.state base amount}) := by
  apply exprStatement
  have rhs := incrementRead c r base amount pointer localAmount fit bound
  have resolve := RefResolution.member c r "schedule" base scheduleLayout 4 (by decide) pointer 13 (by decide)
  have read := readAt c r base 4 _ (loadCursor c r base)
  have applied := Inv40.addWords c.checked (cursorAt r.state base) (amount*durationAt r.state base) bound
  have write := writeCursor c r base (cursorAt r.state base+amount*durationAt r.state base) bound
  exact RefCompound.compound c r _ 12 _ _ _ (memberP 4).value increment.value _ .add bound
    (rhs 13 (by decide)) resolve read applied write

theorem outstandingWord (s : State) (base : Nat) : outstandingAt s base<R := Nat.mod_lt _ (by decide)

theorem debitRuns (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (base amount : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (localAmount : r.lookupLocal? "ethAmount"=some (.word amount))
    (funded : amount≤outstandingAt r.state base) (fit : amount<R) :
    debit.value.eval (n+1) t c r=pure (.normal {r with state:=debitState r.state base amount}) := by
  apply exprStatement
  have word := outstandingWord r.state base
  have fits := lt_of_le_of_lt (Nat.sub_le (outstandingAt r.state base) amount) word
  have rhs := Inv32Guards.readWord 4 c r "ethAmount" amount localAmount
  have resolve := RefResolution.member c r "schedule" base scheduleLayout 3 (by decide) pointer 5 (by decide)
  have read := readAt c r base 3 _ (loadOutstanding c r base)
  have applied := Inv32QuoteExpr.subWord c.checked _ _ word fit funded
  have write := writeOutstanding c r base (outstandingAt r.state base-amount) fits
  exact RefCompound.compound c r _ 4 _ _ _ (memberP 3).value (.var "ethAmount") _ .sub fits
    rhs resolve read applied write

#print axioms creditRuns
#print axioms debitRuns
end Inv08.MainRelease
