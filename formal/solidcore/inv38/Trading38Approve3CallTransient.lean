import Trading38Approve3BodyTransient
import Trading38DirectApproveCall
import Trading38AllowanceBindings
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
private theorem pureBind {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl
theorem approve3CallTransient (n : Nat) (c : Context) (r : Runtime) (o s v : Nat) (x y z : String)
    (O : r.lookupLocal? x=some (.word o)) (S : r.lookupLocal? y=some (.word s)) (V : r.lookupLocal? z=some (.word v))
    (ow : o<2^160) (sw : s<2^160) (fit : v<R) (fields : c.storageFields=pairModel.core.context.storageFields) (events : c.eventDecls=pairModel.core.context.eventDecls) :
    let statement := Source.Stmt.internalCall [] approve3Key [.var x,.var y,.var z]
    ∃ q, Stmt.eval (n+11) pairModel.core.table c r statement=pure (.reverted q (zeroApproval o)) ∨
      (Stmt.eval (n+11) pairModel.core.table c r statement=pure (.normal q) ∧ q.locals=r.locals ∧ q.state.storage=(r.state.storeSlot (slot o s) v).storage ∧ q.state.transient=r.state.transient) := by
  obtain ⟨fn,found,ps,rs,bd⟩ := directHelper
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
  obtain ⟨q,fail|⟨exec,stored,transient⟩⟩ := approve3BodyTransient n {c with checked:=true} bare o s v ow sw fit fields events
  · rw [←bd] at fail
    refine ⟨q,.inl ?_⟩
    rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter fail]; rfl
  · rw [←bd] at exec
    let post := {q with locals:=r.locals}
    refine ⟨post,.inr ⟨?_,rfl,stored,transient⟩⟩
    rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter exec]
    simp [internalCallFinish,rs,collectReturnBindingsRef,collectReturnBindingsRef.collect,internalCallAssign,post]
end Trading38.Allowance
