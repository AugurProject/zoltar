import Trading38SpendCallTransient
import Trading38ApprovalPrep
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart
namespace Trading38.Allowance
theorem prepSpendTransient (n : Nat) (c : Context) (r : Runtime) (o sp v old : Nat)
    (O : r.lookupLocal? "from"=some (.word o)) (S : r.lookupLocal? "spender"=some (.word sp)) (V : r.lookupLocal? "value"=some (.word v))
    (atSlot : r.state.loadSlot (slot o sp)=old) (oldFit : old<R) (enough : old<R-1 → v≤old) (ow : o<2^160) (sw : sp<2^160)
    (on : old<R-1 → o≠0) (sn : old<R-1 → sp≠0) (fit : v<R) (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls) :
    ∃ q, Stmt.eval (n+17) pairModel.core.table c r (prep "from" "spender" spendKey).value=pure (.normal q) ∧ q.locals=r.locals ∧
      q.state.storage=(afterSpend r.state o sp old v).storage ∧ q.state.transient=r.state.transient := by
  obtain ⟨done,ev,locals,storage,tran⟩ := spendCallTransient n c (three r o sp v) o sp old v "_ic_arg_0" "_ic_arg_1" "_ic_arg_2" rfl rfl rfl atSlot oldFit enough ow sw on sn fit fields events
  refine ⟨done.popScope,prepOK (n+15) c r "from" "spender" spendKey o sp v O S V fit _ ev,?_,storage,tran⟩
  change done.locals.drop 1=_
  rw [locals]; rfl
end Trading38.Allowance
