import Trading38MintOverflowExpr
import Trading38UpdateExecution
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Update

theorem mintOverflows (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount))
    (oldFit : r.state.loadSlot 2<R) (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount)
    (isChecked : c.checked=true) (layout : Layout c) :
    Source.Stmt.eval (n+2) t c r mint.value=pure (.reverted r .overflow) := by
  have fail := incrementStatementOverflows n t c r.pushScope amount quantity oldFit valueFit large isChecked layout
  exact Inv32Revert.blockRevert _ t c r r.pushScope _ _
    (Inv32Revert.stop _ _ _ _ _ _ [] _ fail)

theorem updateMintOverflow (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (dst amount : Nat)
    (oldFit : r.state.loadSlot 2<R) (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount)
    (isChecked : c.checked=true) (layout : Layout c) :
    Source.Stmt.eval (n+7) t c (entry r 0 dst amount) body.value=
      pure (.reverted (entry r 0 dst amount) .overflow) := by
  let start := entry r 0 dst amount
  let outer := start.pushScope
  let inner := outer.pushScope
  have cond := zeroResult c inner "from" 0 (by decide) (by rfl)
  have fromFail : Source.Stmt.eval (n+5) t c inner fromStep.value=pure (.reverted inner .overflow) := by
    change Source.Stmt.eval (n+5) t c inner (.ifElse (zeroTest "from") mint.value debit.value)=_
    rw [Inv32Blocks.branch (n+4) t c inner _ _ _ true cond]
    exact mintOverflows (n+2) t c inner amount rfl oldFit valueFit large isChecked layout
  have group := Inv32Revert.blockRevert (n+5) t c outer inner _ _
    (Inv32Revert.stop _ _ _ _ _ _ [toStep.value,transferEvent.value] _ fromFail)
  have skip : Source.Stmt.eval (n+6) t c outer .skip=pure (.normal outer) := by rw [Source.Stmt.eval]
  have param := cleanParamExec (n+5) t c outer "value" amount valueFit rfl
    (by dsimp [outer,start,entry];write_param)
  exact Inv32Revert.blockRevert (n+6) t c start outer _ _
    ((seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ skip).trans
      ((seqStep _ _ _ _ _ _ _ param).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ group))))
end Trading38.Update
