import Trading38MotionExecution
import Inv32Revert
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Motion
theorem zeroGuard (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (name msg : String)
    (look : r.lookupLocal? name=some (.word 0)) :
    Stmt.eval (n+3) t c r (forbid name msg).value = pure (.reverted r (.error msg)) := by
  change Stmt.eval (n+3) t c r (.ifElse (Update.zeroTest name) (.block [.revertError (some msg)]) .skip) = _
  have cond := Update.zeroResult c r name 0 (by decide) look
  rw [Inv32Blocks.branch (n+2) t c r _ _ _ true cond]
  have leaf : Stmt.eval (n+1) t c r.pushScope (.revertError (some msg))=pure (.reverted r.pushScope (.error msg)) := by rw [Stmt.eval]
  exact Inv32Revert.blockRevert (n+1) t c r r.pushScope _ _ (Inv32Revert.stop _ _ _ _ _ _ [] _ leaf)
end Trading38.Motion
