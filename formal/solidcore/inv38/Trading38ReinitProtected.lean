import Trading38ReinitDeadlinePrep
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Reinit

theorem protectedRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt) (issued deadline : Nat)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (df : deadline<R) (localValue : r.lookupLocal? "deadline"=some (.word deadline))
    (fields : c.storageFields=pairModel.core.context.storageFields) (layout : FlagLayout c) :
    ∃ q e,SolidCore.Solidity.Source.Stmt.eval (n+13) pairModel.core.table c r (protectedBody rest)=pure (.reverted q e) := by
  let t := pairModel.core.table
  let inner := r.pushScope
  have guard := entryGuardRun (n+11) t c inner layout
  by_cases clear : flagValue inner.state=0
  · rw [ite_eq_left clear] at guard
    have write := enterRun (n+11) t c inner layout
    have afterSupply : (entered inner).state.loadSlot 2=issued := (enteredSupply inner).trans atSlot
    obtain ⟨q,e,fail⟩ := deadlinePrepRejected n c (entered inner) rest issued deadline positive fit afterSupply df localValue fields
    have captured := Inv32Revert.capture _ t c (entered inner) q _ ["liquidity"] e fail
    exact ⟨q.popScope,e,Inv32Revert.blockRevert _ t c r q _ _
      ((seqStep _ _ _ _ _ _ _ guard).trans ((seqStep _ _ _ _ _ _ _ write).trans
        (Inv32Revert.stop _ _ _ _ _ _ [.assign (.storage "entered") (.word 0)] e captured)))⟩
  · rw [ite_eq_right clear] at guard
    exact ⟨inner.popScope,_,Inv32Revert.blockRevert _ t c r inner _ _
      (Inv32Revert.stop _ _ _ _ _ _
        [.assign (.storage "entered") (.word 1),.captureReturn ["liquidity"] (deadlinePrep rest),
          .assign (.storage "entered") (.word 0)] _ guard)⟩

theorem mainRejected (n : Nat) (c : Context) (r : Runtime) (rest : List SolidCore.Solidity.Source.Stmt) (issued deadline : Nat)
    (positive : 0<issued) (fit : issued<R) (atSlot : r.state.loadSlot 2=issued)
    (df : deadline<R) (localValue : r.lookupLocal? "deadline"=some (.word deadline))
    (fields : c.storageFields=pairModel.core.context.storageFields) (layout : FlagLayout c) :
    ∃ q e,SolidCore.Solidity.Source.Stmt.eval (n+14) pairModel.core.table c r (mainBody rest)=pure (.reverted q e) := by
  obtain ⟨q,e,fail⟩ := protectedRejected n c r.pushScope rest issued deadline positive fit atSlot df localValue fields layout
  exact ⟨q.popScope,e,Inv32Revert.blockRevert _ _ _ r q _ _
    (Inv32Revert.stop _ _ _ _ _ _ [] e fail)⟩
end Trading38.Reinit
