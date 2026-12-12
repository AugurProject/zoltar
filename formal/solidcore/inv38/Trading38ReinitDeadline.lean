import Trading38ReinitRead
import Trading38TransferBody
import Inv32MainWords
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
def timestamp (c : Context) := Shared.norm c.blockEnv.timestamp
def deadlineTerm : SolidCore.Solidity.Source.Expr :=
  .binary .le (.castOp .uintCleanup 256 (.env .blockTimestamp))
    (.castOp .uintCleanup 256 (.var "_sol_mod_param0"))

theorem timestampFit (c : Context) : timestamp c<R := Nat.mod_lt _ (by decide)

theorem timestampExpr (n : Nat) (c : Context) (r : Runtime) :
    SolidCore.Solidity.Source.Expr.evalFuel (n+2) c r (.castOp .uintCleanup 256 (.env .blockTimestamp))=
      pure (.word (timestamp c),r) := by
  apply Inv32Guards.clean
  · exact timestampFit c
  · rw [SolidCore.Solidity.Source.Expr.evalFuel]
    · rfl
    · intro h;cases h

theorem deadlineExpr (c : Context) (r : Runtime) (deadline : Nat)
    (fit : deadline<R) (localValue : r.lookupLocal? "_sol_mod_param0"=some (.word deadline)) :
    SolidCore.Solidity.Source.Expr.eval c r deadlineTerm=pure (.word (if timestamp c≤deadline then 1 else 0),r) := by
  exact Inv32Eval.binary 5 c r .le (by intro h;cases h) (by intro h;cases h) _ _ _ _ _
    (timestampExpr 3 c r) (Transfer.readClean 3 c r "_sol_mod_param0" deadline fit localValue)
    (Inv32MainWords.leC c.checked _ _ (timestampFit c) fit)

theorem deadlineGuard (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (deadline : Nat)
    (fit : deadline<R) (localValue : r.lookupLocal? "_sol_mod_param0"=some (.word deadline)) :
    SolidCore.Solidity.Source.Stmt.eval (n+1) t c r (.requireStmt deadlineTerm (some "Deadline expired"))=
      pure (if timestamp c≤deadline then .normal r else .reverted r (.error "Deadline expired")) := by
  have ev := deadlineExpr c r deadline fit localValue
  by_cases allowed : timestamp c≤deadline
  · rw [ite_eq_left allowed] at ev
    rw [ite_eq_left allowed,SolidCore.Solidity.Source.Stmt.eval]
    dsimp only
    rw [ev]
    rfl
  · rw [ite_eq_right allowed] at ev
    rw [ite_eq_right allowed,SolidCore.Solidity.Source.Stmt.eval]
    dsimp only
    rw [ev]
    rfl
end Trading38.Reinit
