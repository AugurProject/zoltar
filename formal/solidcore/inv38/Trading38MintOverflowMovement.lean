import Trading38MintOverflowArgs
import Trading38MotionExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Motion

theorem movementMintOverflow (n : Nat) (c : Context) (r : Runtime) (dst amount : Nat)
    (addressFit : dst<2^160) (nonzero : dst≠0) (oldFit : r.state.loadSlot 2<R)
    (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount) (layout : Layout c) :
    ∃ q,Source.Stmt.eval (n+12) pairModel.core.table c
      (r.withFrame (frame .mint dst 0 amount)) (shape .mint).value=pure (.reverted q .overflow) := by
  let t := pairModel.core.table
  let start := r.withFrame (frame .mint dst 0 amount)
  let outer := start.pushScope
  let inner := outer.pushScope
  obtain ⟨q,fail⟩ := invokeMintOverflow n c inner dst amount rfl rfl oldFit valueFit large layout
  have guard := guardRun (n+8) t c inner "account" "ERC20 mint receiver must not be the zero address"
    dst rfl (lt_trans addressFit (by decide)) nonzero
  have inside := Inv32Revert.blockRevert (n+10) t c outer q _ _
    ((seqStep _ _ _ _ _ _ _ guard).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ fail))
  have skip : Source.Stmt.eval (n+11) t c outer .skip=pure (.normal outer) := by rw [Source.Stmt.eval]
  have param := cleanParamExec (n+10) t c outer "value" amount valueFit rfl
    (by dsimp [outer,start,frame];write_param)
  exact ⟨q.popScope.popScope,Inv32Revert.blockRevert _ t c start q.popScope _ _
    ((seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ param).trans
      (Inv32Revert.stop _ _ _ _ _ _ [] _ inside)))⟩
end Trading38.Motion
