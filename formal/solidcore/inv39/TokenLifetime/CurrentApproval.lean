import Inv39DeniedPrep
import Inv39DirectApproveCall
import Inv39DenyEntry
import Inv39PublicMint

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
open Inv32Shapes Inv03.Bodies Inv39.Allowance
namespace Inv39.TokenLifetime.CurrentApproval

structure Separate (A : Nat → Prop) (caller spender : Nat) : Prop where
  balances : ∀ a, A a → Shared.norm (slot caller spender) ≠ Shared.norm (balanceSlot a)
  issued : Shared.norm (slot caller spender) ≠ Shared.norm circulating.slot
  ceiling : Shared.norm (slot caller spender) ≠ Shared.norm theoretical.slot

private def callerExpr : Pattern Source.Expr := ⟨.caller, fun | .caller => true | _ => false, by
  intro expr valid
  cases expr <;> first | rfl | contradiction⟩

private def directShape := block [Stmt_skip, param "value", Stmt_skip,
  block [Transfer.address "owner" (Option_some callerExpr), prep "owner" "spender" approve3Key, ret (num 1)]]

private def directMeta (f : FunctionDef) : Bool := match f.params, f.returns with
  | [⟨"spender", .address, false⟩, ⟨"value", .uint256, false⟩], [⟨"_ret0", .bool, false⟩] => true
  | _, _ => false

private def directFound := ((model.core.findFunctionByName? "approve").map
  fun f => directMeta f && directShape.test f.body) == some true

private theorem directChecked : directFound := by native_decide

theorem directLink : ∃ f, model.core.findFunctionByName? "approve"=some f ∧ f.params=[⟨"spender",.address,false⟩,⟨"value",.uint256,false⟩] ∧
    f.returns=[⟨"_ret0",.bool,false⟩] ∧ f.body=directShape.value := by
  have cert := directChecked; unfold directFound at cert
  cases eq:model.core.findFunctionByName? "approve" with
  | none => simp [eq] at cert
  | some f =>
    simp only [eq,Option.map_some,beq_iff_eq,Option.some.injEq,Bool.and_eq_true] at cert
    obtain ⟨m,b⟩ := cert
    refine ⟨f,rfl,?_,?_,directShape.sound _ b⟩ <;> unfold directMeta at m <;> split at m <;> simp_all
private theorem returns (e : Source.Expr) (c : Context) (r : Runtime) (v : Nat) (t : FunctionTable) (n : Nat)
    (h : e.evalReturnValue c r = pure (.word v,r)) :
    Stmt.eval (n+1) t c r (.returnValues [e]) = pure (.returned r [.word v]) := by
  have vals : Source.Expr.evalReturnList c r [e] = pure ([.word v],r) := by
    unfold Source.Expr.evalReturnList
    change Source.Expr.evalReturnListFuel (_+1) c r [e] = _
    rw [Source.Expr.evalReturnListFuel]
    change (do let (v,s) ← e.evalReturnValue c r; let (vs,s') ← Source.Expr.evalReturnListFuel _ c s []; pure (v::vs,s'))=_
    rw [h]; rfl
  rw [Stmt.eval]; dsimp only; rw [vals]; rfl

private def directStart (r : Runtime) (sp v : Nat) :=
  r.withFrame [("spender", .word sp), ("value", .word v), ("_ret0", .word 0)]

private theorem directBody (n : Nat) (c : Context) (r : Runtime) (sp v : Nat)
    (ow : c.sender < 2^160) (sw : sp < 2^160) (fit : v < R)
    (fields : c.storageFields = model.core.context.storageFields)
    (events : c.eventDecls = model.core.context.eventDecls) :
    let evaluation := Stmt.eval (n+15) model.core.table c (directStart r sp v) directShape.value
    ∃ q, evaluation = pure (.reverted q (zeroApproval c.sender)) ∨
      (evaluation = pure (.returned q [.word 1]) ∧
        q.state.storage = (r.state.storeSlot (slot c.sender sp) v).storage) := by
  let t := model.core.table
  let enter := directStart r sp v
  let outer := enter.pushScope
  let owned := outer.pushScope.declareLocal "owner" (.word c.sender)
  let ready := three owned c.sender sp v
  have own := Inv32Hoist.declEval (n+12) t c outer.pushScope "owner" .address .caller c.sender
    (by rfl) rfl
  have sk : Stmt.eval (n+14) t c outer .skip = pure (.normal outer) := by rw [Stmt.eval]
  have prm := cleanParamExec (n+13) t c outer "value" v fit rfl
    (by dsimp [outer, enter, directStart]; write_param)
  obtain ⟨done, fail | ⟨ok, _, store⟩⟩ :=
    approve3Call n c ready c.sender sp v "_ic_arg_0" "_ic_arg_1" "_ic_arg_2" rfl rfl rfl ow sw fit fields events
  · have act := prepDenied (n+11) c owned "owner" "spender" approve3Key c.sender sp v rfl rfl rfl fit _ _ fail
    have blk := Inv32Revert.blockRevert (n+13) t c outer done.popScope _ _
      ((seqStep _ _ _ _ _ _ _ own).trans
        (Inv32Revert.stop _ _ _ _ _ _ [(ret (num 1)).value] _ act))
    refine ⟨done.popScope.popScope.popScope, .inl ?_⟩
    exact Inv32Revert.blockRevert _ t c enter done.popScope.popScope _ _
      ((seqStep _ _ _ _ _ _ _ sk).trans ((seqStep _ _ _ _ _ _ _ prm).trans
        ((seqStep _ _ _ _ _ _ _ sk).trans (Inv32Revert.stop _ _ _ _ _ _ [] _ blk))))
  · have act := prepOK (n+11) c owned "owner" "spender" approve3Key c.sender sp v rfl rfl rfl fit _ ok
    have result := returns (.word 1) c done.popScope 1 t (n+12) rfl
    have blk := blockReturned (n+13) t c outer done.popScope _ _
      ((seqStep _ _ _ _ _ _ _ own).trans
        ((seqStep _ _ _ _ _ _ _ act).trans (stop _ _ _ _ _ _ [] _ result)))
    refine ⟨done.popScope.popScope.popScope, .inr ⟨?_, store⟩⟩
    apply blockReturned
    exact (seqStep _ _ _ _ _ _ _ sk).trans ((seqStep _ _ _ _ _ _ _ prm).trans
      ((seqStep _ _ _ _ _ _ _ sk).trans (stop _ _ _ _ _ _ [] _ blk)))

theorem actualApproval (s post : State) (sender self sp v : Nat) (out : List Source.Value) (ow : sender<2^160) (sw : sp<2^160) (vf : v<R)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve") (Child.callContext sender self) s [.word sp,.word v]=some (.returned post out)) :
    post.storage=(s.storeSlot (slot sender sp) v).storage := by
  obtain ⟨f,found,ps,rs,bd⟩ := directLink
  let c := Child.callContext sender self
  let r := CheckedWordCall.initial c s
  have frame : f.initialFrame? [.word sp,.word v]=some [("spender",.word sp),("value",.word v),("_ret0",.word 0)] := by
    unfold FunctionDef.initialFrame? FunctionDef.returnDefaultBindings; rw [ps,rs]; simp [BindingDecl.bindArgs?,BindingDecl.bindArg?,Ty.coerceValue?,BindingDecl.defaultBinding,Ty.defaultValue]
  have ok : f.acceptsValue c.value=true := by simp [c,Child.callContext,FunctionDef.acceptsValue,Contract.context,wordEq]
  obtain ⟨q,bad|⟨ev,stored⟩⟩ := directBody 49985 c r sp v ow sw vf rfl rfl
  · have denied := Child.denied s c f "approve" [.word sp,.word v] _ 50000 found frame ok q _ (bd ▸ bad)
    rw [run] at denied; cases denied
  · have start : f.evalBodyEntry 50000 model.core.table c s [.word sp,.word v]=some (Stmt.eval 50000 model.core.table c (directStart r sp v) f.body) := by
      unfold FunctionDef.evalBodyEntry; rw [ite_eq_left ok,frame]; rfl
    unfold TypeCheck.CheckedContract.callTargetWithContext? at run
    rw [Child.resolve _ _ _ _ _ found frame] at run
    change f.call? 50000 model.core.table c s [.word sp,.word v]=_ at run
    unfold FunctionDef.call? FunctionDef.call at run
    rw [start,bd,ev] at run
    change some (f.callBodyResult s (.returned q [.word 1]))=some (.returned post out) at run
    simp [FunctionDef.callBodyResult,FunctionDef.coerceReturnValues,coerceReturnBindings,coerceReturnBindings.coerce,rs,
      Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,Ty.coerceValue?,Bind.bind,Except.bind,Value.untagFixedBytes,wordEq] at run
    obtain ⟨h,_⟩ := run; subst post; exact stored
end Inv39.TokenLifetime.CurrentApproval
