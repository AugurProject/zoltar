import Uni02Shape
import Inv32Hoist
open SolidCore.Solidity.Source Inv32Division
namespace Uni02
private theorem neZero (n : Nat) (c : Context) (r : Runtime)
    (read : r.lookupLocal? "#read3280"=some (.word 0)) :
    Expr.evalFuel (n+2) c r (.binary .ne (.var "#read3280") (.word 0))=pure (.word 0,r) := by
  apply Inv32Eval.binary _ _ _ _ (by intro h;cases h) (by intro h;cases h) _ _ (.word 0) (.word 0)
  · exact Inv32Guards.readWord _ _ _ _ _ read
  · rw [Expr.evalFuel];rfl
  · rfl
private theorem zeroGuard (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime)
    (read : r.lookupLocal? "#read3280"=some (.word 0)) :
    Stmt.eval (n+1) table c r (.requireStmt (.binary .ne (.var "#read3280") (.word 0))
      (some "Unknown universe"))=pure (.reverted r (.error "Unknown universe")) := by
  rw [Stmt.eval]
  dsimp only
  have evaluation : Expr.eval c r (.binary .ne (.var "#read3280") (.word 0))=pure (.word 0,r) :=
    neZero 1 c r read
  rw [evaluation]
  rfl
/-- A positive, representable fork-time read makes the existing-fork guard reject. -/
theorem forkGuardRejects (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (time : Nat)
    (positive : 0<time) (fit : time<R)
    (read : Expr.evalFuel 5 c r (.index (.var "universe") (.word 0))=pure (.word time,r)) :
    Stmt.eval (n+1) table c r forkGuard.value=pure (.reverted r (.error "Universe already forked")) := by
  have cleaned := Inv32Guards.clean 5 c r _ time fit read
  have operation : BinaryOp.apply c.checked .eq (.word time) (.word 0)=.ok (.word 0) := by
    simpa [Nat.ne_of_gt positive] using Inv32WideGuards.eqWord c.checked time 0 fit (by decide)
  have evaluation : Expr.eval c r (.binary .eq (.castOp .uintCleanup 256
      (.index (.var "universe") (.word 0))) (.word 0))=pure (.word 0,r) := by
    apply Inv32Eval.binary 6 c r .eq (by intro h;cases h) (by intro h;cases h) _ _ (.word time) (.word 0)
    · exact cleaned
    · rw [Expr.evalFuel];rfl
    · exact operation
  change Stmt.eval (n+1) table c r (.requireStmt
    (.binary .eq (.castOp .uintCleanup 256 (.index (.var "universe") (.word 0))) (.word 0))
    (some "Universe already forked"))=_
  rw [Stmt.eval]
  dsimp only
  rw [evaluation]
  rfl
/-- The actual compound registration guard rejects a zero token read, preserving its entry runtime.
    The storage read observation is explicit; this is not a full fork-transaction refinement. -/
theorem tokenGuardRejects (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime)
    (read : Expr.eval c r.pushScope (.index (.var "universe") (.word 3))=pure (.word 0,r.pushScope)) :
    Stmt.eval (n+3) table c r tokenGuard.value=pure (.reverted r (.error "Unknown universe")) := by
  let next := r.pushScope.declareLocal "#read3280" (.word 0)
  have decl := Inv32Hoist.declEval (n+1) table c r.pushScope "#read3280" .address
    (.index (.var "universe") (.word 3)) 0 read (by rfl)
  have found : next.lookupLocal? "#read3280"=some (.word 0) := by rfl
  have reject := zeroGuard (n+1) table c next found
  have stopped := Inv32Revert.stop (n+2) table c next next _ [] (.error "Unknown universe") reject
  have seq := (Inv32FloorStart.seqStep (n+2) table c r.pushScope next _ _ decl).trans stopped
  have done := Inv32Revert.blockRevert (n+2) table c r next _ (.error "Unknown universe") seq
  exact done
end Uni02
