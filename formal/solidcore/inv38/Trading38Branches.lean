import Trading38DebitAssignment
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Update

theorem uncheckedStmt (table : FunctionTable) (c : Context) (r post : Runtime) (fuel : Nat) (s : Source.Stmt)
    (ok : Stmt.eval fuel table {c with checked:=false} r s=pure (.normal post)) :
    Stmt.eval (fuel+1) table c r (.unchecked s)=pure (.normal post) := by rw [Stmt.eval];exact ok

theorem expressionStmt (table : FunctionTable) (c : Context) (r post : Runtime) (fuel : Nat) (e : Source.Expr) (value : Nat)
    (ok : e.eval c r=pure (.word value,post)) :
    Stmt.eval (fuel+1) table c r (.exprStmt e)=pure (.normal post) := by rw [Stmt.eval];dsimp only;rw [ok];rfl

theorem mintRun (table : FunctionTable) (c : Context) (r : Runtime) (fuel amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (fit : r.state.loadSlot 2+amount<R) (layout : Layout c) :
    Stmt.eval (fuel+2) table c r mint.value=pure (.normal {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2+amount)}) :=
  Inv32Blocks.one _ _ _ _ _ _ (incrementStatement _ r.pushScope _ _ _ quantity fit layout)

theorem burnRun (table : FunctionTable) (c : Context) (r : Runtime) (fuel amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (enough : amount≤r.state.loadSlot 2)
    (fit : r.state.loadSlot 2<R) (layout : Layout c) :
    Stmt.eval (fuel+4) table c r burn.value=pure (.normal {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2-amount)}) := by
  let final := {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2-amount)}
  apply Inv32Blocks.one (next:=final.pushScope)
  apply uncheckedStmt
  exact Inv32Blocks.one _ _ _ _ _ _ (decrementStatement {c with checked:=false} r.pushScope.pushScope
    table fuel amount quantity enough fit (Layout.withChecked c layout false))

theorem creditRun (table : FunctionTable) (c : Context) (r : Runtime) (fuel account amount : Nat)
    (recipient : r.lookupLocal? "to"=some (.word account)) (quantity : r.lookupLocal? "value"=some (.word amount))
    (fit : r.state.loadSlot (balanceSlot account)+amount<R) (layout : Layout c) :
    Stmt.eval (fuel+4) table c r credit.value=
      pure (.normal {r with state:=r.state.storeSlot (balanceSlot account) (r.state.loadSlot (balanceSlot account)+amount)}) := by
  let final := {r with state:=r.state.storeSlot (balanceSlot account) (r.state.loadSlot (balanceSlot account)+amount)}
  apply Inv32Blocks.one (next:=final.pushScope)
  apply uncheckedStmt
  apply Inv32Blocks.one (next:=final.pushScope.pushScope)
  apply expressionStmt
  have evaluated : creditExpr.value.eval {c with checked:=false} r.pushScope.pushScope=_ :=
    creditMapping _ _ _ _ 4 recipient quantity fit (Layout.withChecked c layout false)
  exact evaluated
end Trading38.Update
