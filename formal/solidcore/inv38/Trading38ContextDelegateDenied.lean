import Trading38DelegateDenied
import Trading38PublicContext
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Allowance
open Inv39
theorem publicDeniedAt (c : Context) (ctx : PublicContext c) (s : State) (x y old v : Nat) (xw : x<2^160) (yw : y<2^160) (sw : c.sender<2^160) (vf : v<R)
    (atSlot : s.loadSlot (slot x c.sender)=old) (oldFit : old<R) (err : RevertData) (bad : Failure s x y c.sender old v err) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s [.word x,.word y,.word v]=
      some (.reverted s err.untagFixedBytes) := by
  obtain ⟨fn,found,ps,rs,bd⟩ := delegateLink
  let r := CheckedWordCall.initial c s
  let enter := delegateStart r x y v
  let outer := enter.pushScope
  let inner := outer.pushScope
  let named := inner.declareLocal "spender" (.word c.sender)
  have decl := Inv32Hoist.declEval 49997 pairModel.core.table c inner "spender" .address .caller c.sender rfl rfl
  obtain ⟨q,fail⟩ := denyInner 49981 c named x y v old rfl rfl rfl rfl atSlot oldFit vf xw yw sw err (failureCongr (s:=s) (t:=named.state) rfl bad) ctx.fields ctx.events ctx.layout
  have block := Inv32Revert.blockRevert 49998 pairModel.core.table c outer q _ _
    ((seqStep _ _ _ _ _ _ _ decl).trans fail)
  have sk : Stmt.eval 49999 pairModel.core.table c outer .skip=pure (.normal outer) := by rw [Stmt.eval]
  have prm := cleanParamExec 49998 pairModel.core.table c outer "value" v vf rfl (by dsimp [outer,enter,delegateStart]; write_param)
  have ev := Inv32Revert.blockRevert 49999 pairModel.core.table c enter q.popScope _ err ((seqStep _ _ _ _ _ _ _ sk).trans
    ((seqStep _ _ _ _ _ _ _ sk).trans ((seqStep _ _ _ _ _ _ _ prm).trans ((seqStep _ _ _ _ _ _ _ sk).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ block)))))
  have frame : fn.initialFrame? [.word x,.word y,.word v]=some [("from",.word x),("to",.word y),("value",.word v),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : fn.acceptsValue c.value=true := ctx.accepts fn
  apply Transfer.denied s c fn _ _ _ _ found frame ok q.popScope.popScope err
  rw [bd]; exact ev
end Trading38.Allowance
