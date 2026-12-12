import Trading38PublicTransfer
open SolidCore.Solidity SolidCore.Solidity.Source
namespace Trading38.Transfer
theorem denied (s : State) (c : Context) (f : FunctionDef) (name : String) (args : List Source.Value) (frame : Source.Frame) (n : Nat)
    (found : pairModel.core.findFunctionByName? name=some f) (ps : f.initialFrame? args=some frame) (ok : f.acceptsValue c.value)
    (next : Runtime) (err : RevertData) (body : Stmt.eval n pairModel.core.table c ((CheckedWordCall.initial c s).withFrame frame) f.body=pure (.reverted next err)) :
    TypeCheck.CheckedContract.callTargetWithContext? n pairModel (.name name) c s args=some (.reverted s err.untagFixedBytes) := by
  have start : f.evalBodyEntry n pairModel.core.table c s args=some (Stmt.eval n pairModel.core.table c ((CheckedWordCall.initial c s).withFrame frame) f.body) := by
    unfold FunctionDef.evalBodyEntry; rw [ite_eq_left ok,ps]; rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolve _ _ _ _ _ found ps]
  change f.call? n pairModel.core.table c s args=_
  unfold FunctionDef.call? FunctionDef.call
  rw [start,body]; rfl
end Trading38.Transfer
