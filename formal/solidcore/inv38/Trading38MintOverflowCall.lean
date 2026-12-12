import Trading38MintOverflowUpdate
import Trading38UpdateCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Update
private theorem pureBind {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl

theorem mintOverflowCall (n : Nat) (c : Context) (r : Runtime) (dst amount : Nat) (x y z : String)
    (X : r.lookupLocal? x=some (.word 0)) (Y : r.lookupLocal? y=some (.word dst))
    (Z : r.lookupLocal? z=some (.word amount)) (oldFit : r.state.loadSlot 2<R)
    (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount) (layout : Layout c) :
    ∃ q,Source.Stmt.eval (n+8) pairModel.core.table c r
      (.internalCall [] updateKey [.var x,.var y,.var z])=pure (.reverted q .overflow) := by
  obtain ⟨fn,found,ps,rs,bodyEq,_⟩ := updateLinked
  let base := {r with locals:=[]}
  have ev := updateMintOverflow n pairModel.core.table {c with checked:=true} base dst amount
    oldFit valueFit large rfl (Layout.withChecked c layout true)
  rw [←bodyEq] at ev
  let vs := [Value.word 0,.word dst,.word amount]
  have args : Source.Expr.evalRefArgList c r [.var x,.var y,.var z]=pure (vs,r) := by
    change Source.Expr.evalRefArgListFuel (_+1) c r [.var x,.var y,.var z]=_
    simp only [Source.Expr.orderFuel,Source.Expr.listEvalFuel,Nat.reduceAdd,Source.Expr.evalRefArgListFuel,
      Inv32ProductCall.wordArg _ _ _ _ X,Inv32ProductCall.wordArg _ _ _ _ Y,
      Inv32ProductCall.wordArg _ _ _ _ Z,pureBind,vs]
  have enter : internalCallEnter? fn vs r=some (entry base 0 dst amount,r.locals) := by
    unfold internalCallEnter? InternalFunction.initialFrame? InternalFunction.returnDefaultBindings
    rw [ps,rs]
    simp [vs,BindingDecl.bindArgsRef?,BindingDecl.bindArgRef?,BindingDecl.bindArg?,Ty.coerceValue?,
      entry,Runtime.withFrame,base]
  refine ⟨entry base 0 dst amount,?_⟩
  rw [Inv32Internal.call _ _ _ _ _ _ _ _ _ _ _ _ _ args found enter ev]
  rfl
end Trading38.Update
