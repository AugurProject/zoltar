import Trading38SpendBodyTransient
import Trading38SpendCall
import Trading38AllowanceBindings
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
private theorem pureBind {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl
theorem spendCallTransient (n : Nat) (c : Context) (r : Runtime) (o s old v : Nat) (x y z : String)
    (O : r.lookupLocal? x=some (.word o)) (S : r.lookupLocal? y=some (.word s)) (V : r.lookupLocal? z=some (.word v))
    (atSlot : r.state.loadSlot (slot o s)=old) (oldFit : old<R) (enough : old<R-1 → v≤old) (ow : o<2^160) (sw : s<2^160) (on : old<R-1 → o≠0) (sn : old<R-1 → s≠0) (fit : v<R)
    (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls) :
    ∃ q, Stmt.eval (n+15) pairModel.core.table c r (.internalCall [] spendKey [.var x,.var y,.var z])=pure (.normal q) ∧
      q.locals=r.locals ∧ q.state.storage=(afterSpend r.state o s old v).storage ∧ q.state.transient=r.state.transient := by
  obtain ⟨fn,found,ps,rs,bd⟩ := spendLink
  let values := [Source.Value.word o,.word s,.word v]
  let bare := {r with locals:=[]}
  let entry := bare.withFrame (args3 o s v)
  have args : Expr.evalRefArgList c r [.var x,.var y,.var z]=pure (values,r) := by
    change Expr.evalRefArgListFuel (_+1) c r [.var x,.var y,.var z]=_
    simp only [Expr.orderFuel,Expr.listEvalFuel,Nat.reduceAdd,Expr.evalRefArgListFuel,Inv32ProductCall.wordArg _ _ _ _ O,
      Inv32ProductCall.wordArg _ _ _ _ S,Inv32ProductCall.wordArg _ _ _ _ V,pureBind,values]
  have enter : internalCallEnter? fn values r=some (entry,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]; simp [params3,params2,values,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,Ty.coerceValue?,
      args3,Runtime.withFrame,entry,bare]
  obtain ⟨q,exec,_,stored,tran⟩ := spendBodyTransient n {c with checked:=true} bare o s old v ow sw on sn atSlot oldFit fit enough fields events
  rw [←bd] at exec
  let returned := {q with locals:=r.locals}
  refine ⟨returned,?_,rfl,stored,tran⟩
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter exec]
  simp [internalCallFinish,rs,collectReturnBindingsRef,collectReturnBindingsRef.collect,internalCallAssign,returned]
end Trading38.Allowance
