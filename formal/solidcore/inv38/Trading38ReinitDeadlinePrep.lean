import Trading38ReinitDeadlineBody
import Inv32Hoist
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Reinit

theorem deadlinePrepRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt) (issued deadline : Nat)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (df : deadline<R) (localValue : r.lookupLocal? "deadline"=some (.word deadline))
    (fields : c.storageFields=pairModel.core.context.storageFields) :
    ∃ q e,SolidCore.Solidity.Source.Stmt.eval (n+11) pairModel.core.table c r (deadlinePrep rest)=pure (.reverted q e) := by
  let t := pairModel.core.table
  let one := r.pushScope.declareLocal "_sol_mod_arg0" (.word deadline)
  let two := one.declareLocal "_sol_mod_param0" (.word deadline)
  have arg := Inv32Hoist.declEval (n+9) t c r.pushScope "_sol_mod_arg0" .uint256 (cleanVar "deadline") deadline
    (Transfer.readClean 1 c r.pushScope "deadline" deadline df localValue) rfl
  have param := Inv32Hoist.declEval (n+9) t c one "_sol_mod_param0" .uint256 (cleanVar "_sol_mod_arg0") deadline
    (Transfer.readClean 1 c one "_sol_mod_arg0" deadline df rfl) rfl
  obtain ⟨q,e,fail⟩ := deadlineBodyRejected n c two rest issued deadline positive fit atSlot df rfl fields
  exact ⟨q.popScope,e,Inv32Revert.blockRevert _ t c r q _ _
    ((seqStep _ _ _ _ _ _ _ arg).trans ((seqStep _ _ _ _ _ _ _ param).trans
      (Inv32Revert.stop _ _ _ _ _ _ [] _ fail)))⟩
end Trading38.Reinit
