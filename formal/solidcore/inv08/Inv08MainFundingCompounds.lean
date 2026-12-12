import Inv08MainFundingIncrement
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

private theorem exprStatement (n : Nat) (table : FunctionTable) (c : Context) (r post : Runtime)
    (expr : Source.Expr) (value : Nat) (evaluated : expr.eval c r=pure (.word value,post)) :
    Stmt.eval (n+1) table c r (.exprStmt expr)=pure (.normal post) := by
  rw [Stmt.eval]
  dsimp only
  rw [evaluated]
  rfl

def outstandingState (state : State) (base amount : Nat) := state.storeSlot (memberSlot base 1)
  (MainRelease.outstandingAt state base+amount)
def cursorState (state : State) (base amount : Nat) := state.storeSlot (memberSlot base 2)
  (cursorAt state base+amount*throughAt state)
def cursorScale := MainIntegral.twice (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_mul
  (Inv03.Bodies.wvar "ethAmount") (Inv03.Bodies.clean (refField "releasedThrough")))

theorem outstandingRuns (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (base amount : Nat)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (found : r.lookupLocal? "ethAmount"=some (.word amount))
    (bound : MainRelease.outstandingAt r.state base+amount<R) :
    Stmt.eval (n+1) table c r outstanding.value=
      pure (.normal {r with state:=outstandingState r.state base amount}) := by
  apply exprStatement
  have rhs := Inv32Guards.readWord 4 c r "ethAmount" amount found
  have resolve := RefResolution.member c r "schedule" base scheduleLayout 3 (by decide) pointer 5 (by decide)
  have read := MainRelease.readAt c r base 3 _ (MainRelease.loadOutstanding c r base)
  have applied := Inv40.addWords c.checked (MainRelease.outstandingAt r.state base) amount bound
  have write := MainRelease.writeOutstanding c r base (MainRelease.outstandingAt r.state base+amount) bound
  exact RefCompound.compound c r _ 4 _ _ _ (memberP 3).value (.var "ethAmount") _ .add bound
    rhs resolve read applied write

theorem cursorScaleRead (c : Context) (r : Runtime) (base amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (found : r.lookupLocal? "ethAmount"=some (.word amount)) (fit : amount<R)
    (bound : cursorAt r.state base+amount*throughAt r.state<R) :
    Inv40.Reads c r cursorScale.value (amount*throughAt r.state) := by
  have product := lt_of_le_of_lt (Nat.le_add_left _ _) bound
  have clock := ReleaseQuote.readClean (throughRead c r fields) (MainCheckpoint.throughWordFits _)
  have mul := ReleaseQuote.binary (ReleaseQuote.readClean (localReads c r "ethAmount" amount found) fit)
    clock .mul (by intro h;cases h) (by intro h;cases h)
    (Inv03.Expressions.mulWord c.checked _ _ fit (MainCheckpoint.throughWordFits _) product)
  exact MainClone.double mul product

theorem cursorRuns (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (base amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (pointer : r.lookupLocal? "schedule"=some (scheduleRef base))
    (found : r.lookupLocal? "ethAmount"=some (.word amount)) (fit : amount<R)
    (bound : cursorAt r.state base+amount*throughAt r.state<R) :
    Stmt.eval (n+1) table c r cursor.value=
      pure (.normal {r with state:=cursorState r.state base amount}) := by
  apply exprStatement
  have rhs := cursorScaleRead c r base amount fields found fit bound
  have resolve := RefResolution.member c r "schedule" base scheduleLayout 4 (by decide) pointer 12 (by decide)
  have read := MainRelease.readAt c r base 4 _ (loadCursor c r base)
  have applied := Inv40.addWords c.checked (cursorAt r.state base) (amount*throughAt r.state) bound
  have write := MainRelease.writeCursor c r base (cursorAt r.state base+amount*throughAt r.state) bound
  exact RefCompound.compound c r _ 11 _ _ _ (memberP 4).value cursorScale.value _ .add bound
    (rhs 12 (by decide)) resolve read applied write

end Inv08.MainFunding
