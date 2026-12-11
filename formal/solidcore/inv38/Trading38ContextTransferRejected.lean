import Trading38TransferRejected
import Trading38PublicContext
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Trading38.Transfer
theorem transferRejectedAt (c : Context) (ctx : PublicContext c) (s : State) (dst val : Nat) (sv : c.sender<2^160) (dv : dst<2^160) (vw : val<R)
    (err : RevertData) (bad : Rejection s c.sender dst val err) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transfer") c s [.word dst,.word val] =
      some (.reverted s err.untagFixedBytes) := by
  obtain ⟨f,found,ps,rs,bd⟩ := publicLink
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word dst,.word val] = some [("to",.word dst),("value",.word val),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : f.acceptsValue c.value=true := ctx.accepts f
  have beginCall : f.evalBodyEntry 50000 pairModel.core.table c s [.word dst,.word val] =
      some (Stmt.eval 50000 pairModel.core.table c (start r dst val) f.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left ok,frame]; rfl
  obtain ⟨out,ev⟩ := bodyRejected 49983 c r dst val sv dv vw err (by cases bad with | low a b h => exact .low a b h | zero z => exact .zero z) ctx.layout
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [Transfer.resolve _ _ _ _ _ found frame]
  change f.call? 50000 pairModel.core.table c s [.word dst,.word val] = _
  unfold FunctionDef.call? FunctionDef.call
  rw [beginCall,bd,ev]
  rfl
end Trading38.Transfer
