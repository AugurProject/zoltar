import Trading38MintOverflowMovement
import Trading38MotionCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Motion
private theorem pureBind {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl

theorem mintCallOverflow (n : Nat) (c : Context) (r : Runtime) (dst amount : Nat) (x z : String)
    (X : r.lookupLocal? x=some (.word dst)) (Z : r.lookupLocal? z=some (.word amount))
    (addressFit : dst<2^160) (nonzero : dst≠0) (oldFit : r.state.loadSlot 2<R)
    (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount) (layout : Layout c) :
    ∃ q,Source.Stmt.eval (n+13) pairModel.core.table c r
      (.internalCall [] (key .mint) (exprs .mint x x z))=pure (.reverted q .overflow) := by
  obtain ⟨fn,found,ps,rs,bodyEq⟩ := linked .mint
  let base := {r with locals:=[]}
  let inner := base.withFrame (frame .mint dst 0 amount)
  have args : Source.Expr.evalRefArgList c r (exprs .mint x x z)=pure (values .mint dst 0 amount,r) := by
    simp only [exprs,values,reduceCtorEq,ite_false,Source.Expr.evalRefArgList,
      Source.Expr.orderFuel,Source.Expr.listEvalFuel,Nat.reduceAdd,Source.Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ X,Inv32ProductCall.wordArg _ _ _ _ Z,pureBind]
  have enter : internalCallEnter? fn (values .mint dst 0 amount) r=some (inner,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [values,params,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,Ty.coerceValue?,
      Runtime.withFrame,inner,frame,base]
  obtain ⟨q,failed⟩ := movementMintOverflow n {c with checked:=true} base dst amount addressFit nonzero
    oldFit valueFit large (Layout.withChecked c layout true)
  rw [←bodyEq] at failed
  refine ⟨q,?_⟩
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter failed]
  rfl
end Trading38.Motion
