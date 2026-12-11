import Trading38MintOverflowCall
import Trading38MotionArgs
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Motion

theorem invokeMintOverflow (n : Nat) (c : Context) (r : Runtime) (dst amount : Nat)
    (account : r.lookupLocal? "account"=some (.word dst))
    (quantity : r.lookupLocal? "value"=some (.word amount))
    (oldFit : r.state.loadSlot 2<R) (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount)
    (layout : Layout c) :
    ∃ q,Source.Stmt.eval (n+10) pairModel.core.table c r (argsBlock .mint).value=pure (.reverted q .overflow) := by
  let t := pairModel.core.table
  let a := stageA r 0
  let b := stageB r 0 dst
  let ready := stageC r 0 dst amount
  have xv := Inv32Hoist.declEval (n+8) t c r.pushScope "_ic_arg_0" .address (.word 0) 0 rfl rfl
  have yv := Inv32Hoist.declEval (n+8) t c a "_ic_arg_1" .address (.var "account") dst
    (Inv32Guards.readWord _ _ _ _ _ account) rfl
  have z : (Inv03.Bodies.wvar "value").value.eval c b=pure (.word amount,b) :=
    Inv32Guards.clean _ _ _ _ _ valueFit (Inv32Guards.readWord _ _ _ _ _ quantity)
  have zv := Inv32Hoist.declEval (n+8) t c b "_ic_arg_2" .uint256 _ amount z rfl
  obtain ⟨q,called⟩ := Update.mintOverflowCall n c ready dst amount "_ic_arg_0" "_ic_arg_1" "_ic_arg_2"
    rfl rfl rfl oldFit valueFit large layout
  have cap := Inv32Revert.capture _ t c ready q _ [] _ called
  exact ⟨q.popScope,Inv32Revert.blockRevert _ t c r q _ _
    ((seqStep _ _ _ _ _ _ _ xv).trans ((seqStep _ _ _ _ _ _ _ yv).trans
      ((seqStep _ _ _ _ _ _ _ zv).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ cap))))⟩
end Trading38.Motion
