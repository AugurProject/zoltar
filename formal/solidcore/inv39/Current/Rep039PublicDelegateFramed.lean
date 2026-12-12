import Rep039DelegateBodyFramed
import Rep039PublicDelegate
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39
theorem publicTransferFromFramed (s : State) (A : Nat → Prop) (b : Balances) (src dst val caller self old : Nat)
    (sv : src<2^160) (dv : dst<2^160) (cv : caller<2^160) (sn : src≠0) (dn : dst≠0) (cn : old<R-1 → caller≠0) (S : A src) (D : A dst)
    (atSlot : s.loadSlot (slot src caller)=old) (oldFit : old<R) (allowed : old<R-1 → val≤old) (separate : old<R-1 → Separate A src caller)
    (sep : SlotSeparation A) (book : Books A s b) (enough : val≤balance src b) (fit : total b<R) :
    ∃ post, TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "transferFrom") (Rep039.Burn.callContext caller self) s [.word src,.word dst,.word val] =
      some (.returned post [.word 1]) ∧ Books A post (move src dst val b) ∧ post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧
      post.storage=(ERC20.afterTo (ERC20.afterFrom (afterSpend s src caller old val) src val) dst val).storage := by
  obtain ⟨f,found,ps,rs,bd⟩ := delegateLink
  let c := Rep039.Burn.callContext caller self
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word src,.word dst,.word val] = some [("from",.word src),("to",.word dst),("value",.word val),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : f.acceptsValue c.value=true := by simp [c,Rep039.Burn.callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  have beginCall : f.evalBodyEntry 50000 model.core.table c s [.word src,.word dst,.word val] =
      some (Stmt.eval 50000 model.core.table c (delegateStart r src dst val) f.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left ok,frame]; rfl
  obtain ⟨out,ev,books,cap,stored⟩ := delegateBodyFramed 49981 c r A b src dst val old S D sv dv cv sn dn cn atSlot oldFit allowed separate (Books.ofStorageEq (s:=s) rfl book) sep enough fit rfl rfl
  let post := {out.state with constructorOutput? := none, rawReturnData? := none}
  have exactStore : post.storage=(ERC20.afterTo (ERC20.afterFrom (afterSpend s src caller old val) src val) dst val).storage := by
    by_cases finite : old<R-1 <;>
      simpa only [ERC20.afterTo,ERC20.afterFrom,afterSpend,finite,sn,dn,ite_true,ite_false,State.loadSlot,State.storeSlot,r,CheckedWordCall.initial,c,Rep039.Burn.callContext,post] using stored
  refine ⟨post,?_,Books.ofStorageEq (s:=out.state) rfl books,cap,exactStore⟩
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [Rep039.Burn.resolve _ _ _ _ _ found frame]
  change f.call? 50000 model.core.table c s [.word src,.word dst,.word val] = _
  unfold FunctionDef.call? FunctionDef.call
  rw [beginCall,bd,ev]
  change some (f.callBodyResult s (.returned out [.word 1]))=_
  simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,coerceReturnBindings,coerceReturnBindings.coerce,
    rs,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,Value.untagFixedBytes,wordEq,post]
end Rep039.Allowance
