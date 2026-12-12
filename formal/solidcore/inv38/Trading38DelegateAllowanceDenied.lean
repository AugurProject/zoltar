import Trading38DelegateBinding
import Trading38DeniedSpendCall
import Trading38DeniedPrep
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Allowance
/-- A positive debit of the lock reverts before the transfer when its allowance is zero. -/
theorem lockDebitBody (n : Nat) (c : Context) (r : Runtime) (dst value : Nat)
    (valueFit : value<R) (positive : 0<value) (zero : r.state.loadSlot (slot lock c.sender)=0)
    (fields : c.storageFields=pairModel.core.context.storageFields) :
    ∃ out,Stmt.eval (n+19) pairModel.core.table c (delegateStart r lock dst value) publicShape.value=pure (.reverted out lowAllowance) := by
  let t := pairModel.core.table
  let enter := delegateStart r lock dst value
  let outer := enter.pushScope
  let inner := outer.pushScope
  let named := inner.declareLocal "spender" (.word c.sender)
  let ready := three named lock c.sender value
  have own := Inv32Hoist.declEval (n+16) t c inner "spender" .address .caller c.sender rfl rfl
  obtain ⟨done,rejected⟩ := deniedSpendCall n c ready lock c.sender 0 value "_ic_arg_0" "_ic_arg_1" "_ic_arg_2"
    rfl rfl rfl zero (by decide) (by decide) valueFit lowAllowance (.short positive) fields
  have denied := prepDenied (n+15) c named "from" "spender" spendKey lock c.sender value rfl rfl rfl valueFit done lowAllowance rejected
  have block := Inv32Revert.blockRevert (n+17) t c outer done.popScope _ _
    ((seqStep _ _ _ _ _ _ _ own).trans (Inv32Revert.stop _ _ _ _ _ _
      [(prep "from" "to" (Motion.key .transfer)).value,(Inv03.Bodies.ret (Inv03.Bodies.num 1)).value] _ denied))
  have skip : Stmt.eval (n+18) t c outer .skip=pure (.normal outer) := by rw [Stmt.eval]
  have param := cleanParamExec (n+17) t c outer "value" value valueFit rfl (by dsimp [outer,enter,delegateStart];write_param)
  refine ⟨done.popScope.popScope.popScope,?_⟩
  exact Inv32Revert.blockRevert _ t c enter done.popScope.popScope _ _
    ((seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ skip).trans
      ((seqStep _ _ _ _ _ _ _ param).trans ((seqStep _ _ _ _ _ _ _ skip).trans
        (Inv32Revert.stop _ _ _ _ _ _ [] _ block)))))

theorem publicLockDebitDenied (s : State) (caller dst value self : Nat)
    (valueFit : value<R) (positive : 0<value)
    (zero : s.loadSlot (slot lock caller)=0) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) s [.word lock,.word dst,.word value]=
      some (.reverted s lowAllowance) := by
  obtain ⟨f,found,params,returns,body⟩ := delegateLink
  let c := Transfer.callContext caller self
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word lock,.word dst,.word value]=some [("from",.word lock),("to",.word dst),("value",.word value),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have accepts : f.acceptsValue c.value=true := by simp [c,Transfer.callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  obtain ⟨out,rejected⟩ := lockDebitBody 49981 c r dst value valueFit positive zero rfl
  have denial := Transfer.denied s c f "transferFrom" [.word lock,.word dst,.word value] _ 50000 found frame accepts out lowAllowance (body ▸ rejected)
  exact denial
end Trading38.Allowance
