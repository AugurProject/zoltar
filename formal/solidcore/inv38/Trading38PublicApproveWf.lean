import Trading38PermitExecutionWf
import Trading38ApprovePublicBodyTransient
import Trading38PublicApprove
import Trading38WorldWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
theorem actualApprovalFramed (s post : State) (sender self sp v : Nat) (out : List Source.Value) (ow : sender<2^160) (sw : sp<2^160) (vf : v<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext sender self) s [.word sp,.word v]=some (.returned post out)) :
    post.storage=(s.storeSlot (slot sender sp) v).storage ∧ post.transient=s.transient := by
  obtain ⟨f,found,ps,rs,bd⟩ := directLink
  let c := Transfer.callContext sender self
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word sp,.word v]=some [("spender",.word sp),("value",.word v),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings; rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : f.acceptsValue c.value=true := by simp [c,Transfer.callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  obtain ⟨q,bad|⟨ev,stored,transient⟩⟩ := directBodyTransient 49985 c r sp v ow sw vf rfl rfl
  · have denied := Transfer.denied s c f "approve" [.word sp,.word v] _ 50000 found frame ok q _ (bd ▸ bad)
    rw [run] at denied; cases denied
  · have start : f.evalBodyEntry 50000 pairModel.core.table c s [.word sp,.word v]=some (Stmt.eval 50000 pairModel.core.table c (directStart r sp v) f.body) := by
      unfold FunctionDef.evalBodyEntry; rw [ite_eq_left ok,frame]; rfl
    unfold TypeCheck.CheckedContract.callTargetWithContext? at run
    rw [Transfer.resolve _ _ _ _ _ found frame] at run
    change f.call? 50000 pairModel.core.table c s [.word sp,.word v]=_ at run
    unfold FunctionDef.call? FunctionDef.call at run
    rw [start,bd,ev] at run
    change some (f.callBodyResult s (.returned q [.word 1]))=some (.returned post out) at run
    simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,coerceReturnBindings,coerceReturnBindings.coerce,rs,
      Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,Value.untagFixedBytes,wordEq] at run
    obtain ⟨h,_⟩ := run; subst post; exact ⟨stored,transient⟩
theorem actualApprovalWf (s post : State) (sender self sp v : Nat) (out : List Source.Value)
    (ow : sender<2^160) (sw : sp<2^160) (vf : v<R)
    (wf : StorageMap.WF s.storage) (tf : StorageMap.WF s.transient)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "approve") (Transfer.callContext sender self) s [.word sp,.word v]=some (.returned post out)) :
    Auth.TwinWf post := by
  obtain ⟨stored,transient⟩ := actualApprovalFramed s post sender self sp v out ow sw vf run
  constructor
  · rw [stored]
    exact Auth.wfStore _ _ _ wf
  · rw [transient]
    exact tf
end Trading38.Allowance
