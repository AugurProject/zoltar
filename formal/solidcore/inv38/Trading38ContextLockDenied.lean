import Trading38DelegateAllowanceDenied
import Trading38PublicContext
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
theorem publicLockDebitDeniedAt (c : Context) (ctx : PublicContext c) (s : State) (dst value : Nat)
    (valueFit : value<R) (positive : 0<value)
    (zero : s.loadSlot (slot lock c.sender)=0) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s [.word lock,.word dst,.word value]=
      some (.reverted s lowAllowance) := by
  obtain ⟨f,found,params,returns,body⟩ := delegateLink
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word lock,.word dst,.word value]=some [("from",.word lock),("to",.word dst),("value",.word value),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [params,returns]
    simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have accepts : f.acceptsValue c.value=true := ctx.accepts f
  obtain ⟨out,rejected⟩ := lockDebitBody 49981 c r dst value valueFit positive zero ctx.fields
  have denial := Transfer.denied s c f "transferFrom" [.word lock,.word dst,.word value] _ 50000 found frame accepts out lowAllowance (body ▸ rejected)
  exact denial
end Trading38.Allowance
