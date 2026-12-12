import Rep039BurnMovement
import Rep039BurnPublic
import Rep039RejectCall
import Inv39ZeroCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Rep039.Burn
open Inv39
/-- Current public burn propagates a cap-guard failure through its complete owner modifier. -/
theorem wrapRejected (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (a v : Nat)
    (fit : v<R) (senderFit : c.sender<R) (fields : c.immutableFields=model.core.context.immutableFields)
    (authorized : r.state.immutable? "zoltar"=some (.word c.sender)) (next : Runtime) (err : RevertData)
    (body : Stmt.eval (n+1) t c (enter r a v).pushScope.pushScope.pushScope effects.value = pure (.reverted next err)) :
    Stmt.eval (n+5) t c (enter r a v) shape.value = pure (.reverted next.popScope.popScope.popScope err) := by
  let start := enter r a v
  let outer := start.pushScope
  let middle := outer.pushScope
  let inner := middle.pushScope
  have guard := Inv39.authorized c t inner (n+1) fields senderFit authorized
  have call := Inv32Revert.capture _ t c inner next _ [] err body
  have modBlock := Inv32Revert.blockRevert (n+2) t c middle next _ err ((seqStep _ _ _ _ _ _ _ guard).trans
    (Inv32Revert.stop _ _ _ _ _ _ [] _ call))
  have group := Inv32Revert.blockRevert _ t c outer next.popScope _ err (Inv32Revert.stop _ _ _ _ _ _ [] _ modBlock)
  have skip : Stmt.eval (n+4) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  have param := cleanParamExec (n+3) t c outer "valueAttoRep" v fit rfl (by dsimp [outer,start,enter]; write_param)
  apply Inv32Revert.blockRevert
  exact (seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ param).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ group))
theorem dispatchRejected (s : State) (sender self a v : Nat) (next : Runtime) (err : RevertData)
    (ev : let c := callContext sender self
          Stmt.eval 50000 model.core.table c (enter (CheckedWordCall.initial c s) a v) shape.value = pure (.reverted next err)) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s [.word a,.word v] =
      some (.reverted s err.untagFixedBytes) := by
  obtain ⟨f,found,ps,rs,bd⟩ := linked
  let c := callContext sender self
  let r := enter (CheckedWordCall.initial c s) a v
  have frame : f.initialFrame? [.word a,.word v] = some [("account",.word a),("valueAttoRep",.word v)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings
    rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?]
  have ok : f.acceptsValue c.value=true := by simp [c,callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  have start : f.evalBodyEntry 50000 model.core.table c s [.word a,.word v] =
      some (Stmt.eval 50000 model.core.table c r f.body) := by
    unfold FunctionDef.evalBodyEntry
    rw [ite_eq_left ok,frame]; rfl
  unfold TypeCheck.CheckedContract.callTargetWithContext?
  rw [resolve _ _ _ _ _ found frame]
  change f.call? 50000 model.core.table c s [.word a,.word v] = _
  unfold FunctionDef.call? FunctionDef.call
  rw [start,bd]
  change Stmt.eval 50000 _ c r _ = pure (.reverted next err) at ev
  rw [ev]
  rfl
inductive Rejection (s : State) (account amount : Nat) : RevertData → Prop where
  | low (nonzero : account≠0) (insufficient : s.loadSlot (balanceSlot account)<amount) : Rejection s account amount Rep039.RejectedERC20.lowFunds
  | zero (bad : account=0) : Rejection s account amount (.error "ERC20 burn account must not be the zero address")

theorem goRejected (n : Nat) (c : Context) (r : Runtime) (account amount : Nat)
    (A : r.lookupLocal? "account"=some (.word account)) (V : r.lookupLocal? "valueAttoRep"=some (.word amount))
    (valid : account<2^160) (fit : amount<R) (err : RevertData) (bad : Rejection r.state account amount err)
    (fields : c.storageFields=model.core.context.storageFields) :
    ∃ next,Stmt.eval (n+15) model.core.table c r go.value=pure (.reverted next err) := by
  let t := model.core.table
  let one := r.pushScope.declareLocal "_ic_arg_0" (.word account)
  let two := one.declareLocal "_ic_arg_1" (.word amount)
  have a := Inv32Hoist.declEval (n+13) t c r.pushScope "_ic_arg_0" .address (.var "account") account
    (Inv32Guards.readWord _ _ _ _ _ A) (by rfl)
  have v := Inv32Hoist.declEval (n+13) t c one "_ic_arg_1" .uint256 (Inv03.Bodies.wvar "valueAttoRep").value amount
    (Inv32Guards.clean _ _ _ _ _ fit (Inv32Guards.readWord _ _ _ _ _ V)) (by rfl)
  have invoke : ∃ next,Stmt.eval (n+13) t c two (.internalCall [] (Motion.key .burn) (Motion.exprs .burn "_ic_arg_0" "" "_ic_arg_1"))=
      pure (.reverted next err) := by
    cases bad with
    | low nz low =>
      exact Rep039.RejectedMotion.rejectedCall n c two .burn account 0 amount "_ic_arg_0" "" "_ic_arg_1" rfl
        (by intro h;cases h) rfl valid (by decide) fit nz (by intro h;cases h) (by decide) low fields
    | zero bad =>
      subst account
      exact Motion.zeroCall n c two .burn 0 0 amount "_ic_arg_0" "" "_ic_arg_1" rfl
        (by intro h;cases h) rfl valid fit (Or.inl rfl)
  obtain ⟨done,called⟩ := invoke
  simp only [Motion.exprs,reduceCtorEq,ite_false] at called
  have failed := Inv32Revert.capture _ t c two done _ [] err called
  refine ⟨done.popScope,?_⟩
  apply Inv32Revert.blockRevert
  exact (seqStep _ _ _ _ _ _ _ a).trans ((seqStep _ _ _ _ _ _ _ v).trans
    (Inv32Revert.stop _ _ _ _ _ _ [] _ failed))

theorem rejectedBurn (s : State) (sender self account amount : Nat)
    (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : account<2^160) (fit : amount<R) (err : RevertData) (bad : Rejection s account amount err) :
    TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s
      [.word account,.word amount]=some (.reverted s err.untagFixedBytes) := by
  let c := callContext sender self
  let r := CheckedWordCall.initial c s
  let inner := (enter r account amount).pushScope.pushScope.pushScope
  have insideBad : Rejection inner.pushScope.state account amount err := by
    cases bad with
    | low nz low => exact .low nz low
    | zero zero => exact .zero zero
  obtain ⟨done,run⟩ := goRejected 49980 c inner.pushScope account amount rfl rfl valid fit err insideBad rfl
  have failing := Inv32Revert.blockRevert 49995 model.core.table c inner done _ err
    (Inv32Revert.stop _ _ _ _ _ _ [cost.value,logged.value] _ run)
  have wrapped := wrapRejected 49995 model.core.table c r account amount fit senderFit rfl authorized _ _ failing
  exact dispatchRejected _ _ _ _ _ _ _ wrapped

/-- Initial physical ledgers suffice: successful source calls derive debit and endpoint guards. -/
theorem successfulBurn (s post : State) (A : Nat → Prop) (b : Balances) (sender self account amount : Nat)
    (out : List Source.Value) (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
    (valid : account<2^160) (seen : A account) (amountFit : amount<R) (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn") (callContext sender self) s
      [.word account,.word amount]=some (.returned post out)) :
    out=[] ∧ Books A post (setBalance account (balance account b-amount) b) ∧
      amount≤balance account b ∧ post.loadSlot theoretical.slot=s.loadSlot theoretical.slot-amount ∧
      post.loadSlot circulating.slot=s.loadSlot circulating.slot-amount := by
  have nz : account≠0 := by
    intro zero
    have failed := rejectedBurn s sender self account amount senderFit authorized valid amountFit _ (.zero zero)
    rw [actual] at failed
    cases failed
  have enough : amount≤balance account b := by
    by_contra! low
    have insufficient : s.loadSlot (balanceSlot account)<amount := by rw [book.balances account seen];exact low
    have failed := rejectedBurn s sender self account amount senderFit authorized valid amountFit _ (.low nz insufficient)
    rw [actual] at failed
    cases failed
  obtain ⟨_,run,books,cap,issued⟩ := publicBurnBoth s A b sender self account amount senderFit authorized valid nz seen sep book enough solvent fit
  rw [actual] at run
  cases run
  exact ⟨rfl,books,enough,cap,issued⟩

#print axioms successfulBurn
end Rep039.Burn
