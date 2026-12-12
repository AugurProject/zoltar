import Trading38ReinitProgram
import Trading38InitGuard
import Inv32Revert
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Reinit

theorem bodyRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt) (issued : Nat)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (fields : c.storageFields=pairModel.core.context.storageFields) :
    ∃ q,SolidCore.Solidity.Source.Stmt.eval (n+8) pairModel.core.table c r (body rest)=
      pure (.reverted q (.error "Already initialized")) := by
  obtain ⟨q,fail⟩ := Initializer.initializedRejects n c r.pushScope issued positive fit atSlot fields
  exact ⟨q.popScope,Inv32Revert.blockRevert _ _ _ r q _ _
    (Inv32Revert.stop _ _ _ _ _ _ rest _ fail)⟩

theorem deadlineBodyRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt) (issued deadline : Nat)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (df : deadline<R) (localValue : r.lookupLocal? "_sol_mod_param0"=some (.word deadline))
    (fields : c.storageFields=pairModel.core.context.storageFields) :
    ∃ q e,SolidCore.Solidity.Source.Stmt.eval (n+10) pairModel.core.table c r (deadlineBody rest)=pure (.reverted q e) := by
  let t := pairModel.core.table
  have guard := deadlineGuard (n+8) t c r.pushScope deadline df localValue
  by_cases allowed : timestamp c≤deadline
  · rw [ite_eq_left allowed] at guard
    obtain ⟨q,fail⟩ := bodyRejected n c r.pushScope rest issued positive fit atSlot fields
    have captured := Inv32Revert.capture _ t c r.pushScope q _ ["liquidity"] _ fail
    exact ⟨q.popScope,_,Inv32Revert.blockRevert _ t c r q _ _
      ((seqStep _ _ _ _ _ _ _ guard).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ captured))⟩
  · rw [ite_eq_right allowed] at guard
    exact ⟨r.pushScope.popScope,_,Inv32Revert.blockRevert _ t c r r.pushScope _ _
      (Inv32Revert.stop _ _ _ _ _ _ [.captureReturn ["liquidity"] (body rest)] _ guard)⟩
end Trading38.Reinit
