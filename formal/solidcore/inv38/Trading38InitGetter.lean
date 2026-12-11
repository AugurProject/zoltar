import Trading38InitGetterShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorFastPath
namespace Trading38.Initializer
theorem expression (c : Context) (r : Runtime) (n : Nat)
    (fields : c.storageFields=pairModel.core.context.storageFields) (fit : r.state.loadSlot 2<R) :
    retExpr.value.evalFuel (n+2) c r = pure (.word (r.state.loadSlot 2),r) := by
  have found : c.storageField? "_totalSupply" = some supplyField.field := by
    change c.storageFields.find? _ = _
    rw [fields]
    exact currentLayout.supply
  have load : r.loadStorageField c "_totalSupply" = .ok (.word (r.state.loadSlot 2)) := by
    unfold Runtime.loadStorageField
    rw [found]
    rfl
  apply Inv32Guards.clean
  · exact fit
  · change Source.Expr.evalFuel (n+1) c r (.storageRead .ref "_totalSupply" []) = _
    rw [Source.Expr.evalFuel]
    change (do let v ← liftM (r.loadStorageField c "_totalSupply"); pure (v,r)) = _
    rw [load]; rfl
theorem run (t : FunctionTable) (c : Context) (r : Runtime) (n : Nat)
    (fields : c.storageFields=pairModel.core.context.storageFields) (fit : r.state.loadSlot 2<R) :
    Stmt.eval (n+3) t c r getterShape.value = pure (.returned r [.word (r.state.loadSlot 2)]) := by
  let inner := r.pushScope.pushScope
  have expr : Source.Expr.evalReturnValue c inner retExpr.value = _ := expression c inner 2 fields fit
  have vals : Source.Expr.evalReturnList c inner [retExpr.value] = pure ([.word (r.state.loadSlot 2)],inner) := by
    change Source.Expr.evalReturnListFuel (_+1+1) c inner [retExpr.value] = _
    rw [Source.Expr.evalReturnListFuel,expr]; rfl
  have tail : Stmt.eval (n+1) t c inner (.returnValues [retExpr.value]) = pure (.returned inner [.word (r.state.loadSlot 2)]) := by
    rw [Stmt.eval]; dsimp only; rw [vals]; rfl
  have block := blockReturned _ t c r.pushScope inner _ _ (stop _ _ _ _ _ _ [] _ tail)
  have skip : Stmt.eval (n+2) t c r.pushScope .skip = pure (.normal r.pushScope) := by rw [Stmt.eval]
  apply blockReturned (next:=r.pushScope)
  exact (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip).trans (stop _ _ _ _ _ _ [] _ block)
end Trading38.Initializer
