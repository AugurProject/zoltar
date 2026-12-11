import Trading38InitFetch
import Inv32Revert
open SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Initializer
/-- The actual initializer guard rejects every positive representable LP supply.
    No lifecycle, reserve, or foreign-call premise is used. -/
theorem initializedRejects (n : Nat) (c : Context) (r : Runtime) (issued : Nat)
    (positive : 0<issued) (fit : issued<R)
    (atSlot : r.state.loadSlot 2=issued)
    (fields : c.storageFields=pairModel.core.context.storageFields) :
    ∃ q, Stmt.eval (n+7) pairModel.core.table c r initializedGuard.value=
      pure (.reverted q (.error "Already initialized")) := by
  let t := pairModel.core.table
  let one := stateTmp r issued
  let two := one.declareLocal "#view45973" (.word issued)
  have zero := Inv32FloorStart.zero (n+5) t c r.pushScope tmp
  have get := fetchRun n c r issued fields atSlot fit
  have decl := Inv32Hoist.declEval (n+5) t c one "#view45973" .uint256
    (.castOp .uintCleanup 256 (.var tmp)) issued
    (Inv32Guards.clean 2 c one (.var tmp) issued fit
      (Inv32Guards.readWord 2 c one tmp issued rfl)) rfl
  have operation : BinaryOp.apply c.checked .eq (.word issued) (.word 0)=.ok (.word 0) := by
    simpa [Nat.ne_of_gt positive] using Inv32WideGuards.eqWord c.checked issued 0 fit (by decide)
  have condition : Expr.eval c two (.binary .eq
      (.castOp .uintCleanup 256 (.var "#view45973")) (.word 0))=pure (.word 0,two) := by
    exact Inv32Eval.binary 4 c two .eq (by intro h;cases h) (by intro h;cases h) _ _ _ _ _
      (Inv32Guards.clean 3 c two _ issued fit
        (Inv32Guards.readWord 3 c two "#view45973" issued rfl))
      (by rw [Expr.evalFuel];rfl) operation
  have reject : Stmt.eval (n+6) t c two (.requireStmt
      (.binary .eq (.castOp .uintCleanup 256 (.var "#view45973")) (.word 0))
      (some "Already initialized"))=pure (.reverted two (.error "Already initialized")) := by
    rw [Stmt.eval];dsimp only;rw [condition];rfl
  refine ⟨two.popScope,Inv32Revert.blockRevert _ _ _ r two _ _ ?_⟩
  exact (seqStep _ _ _ _ _ _ _ zero).trans ((seqStep _ _ _ _ _ _ _ get).trans
    ((seqStep _ _ _ _ _ _ _ decl).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ reject)))
end Trading38.Initializer
