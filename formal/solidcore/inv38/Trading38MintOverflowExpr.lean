import Trading38Supply
import Inv32Revert
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Update
private theorem pureBind {α β : Type} (v : α) (f : α → SolI β) : (pure v >>= f)=f v := rfl
private theorem liftOk {α : Type} (v : α) : (liftM (Except.ok v : Except RevertData α) : SolI α)=pure v := rfl

theorem overflowAdd (checked : Bool) (x y : Nat) (xf : x<R) (yf : y<R) (large : R≤x+y)
    (isChecked : checked=true) :
    Source.BinaryOp.apply checked .add (.word x) (.word y)=.error .overflow := by
  have raw : checkedAdd true x y=.error .overflow := by
    simp only [checkedAdd,show Shared.norm x=x from Nat.mod_eq_of_lt xf,
      show Shared.norm y=y from Nat.mod_eq_of_lt yf]
    rw [ite_eq_left (by simpa using! large)]
  simp [isChecked,Source.BinaryOp.apply,Value.forceAbiLazy,
    Source.BinaryOp.preservesFixedBytesWidth,Source.BinaryOp.applyWord,raw,Bind.bind,Except.bind]

theorem incrementOverflows (n : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount))
    (oldFit : r.state.loadSlot 2<R) (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount)
    (isChecked : c.checked=true) (layout : Layout c) :
    Source.Expr.evalFuel (n+2) c r (updateExpr .add)=throw (SolidityFailure.revert .overflow) := by
  have resolve : Source.Expr.resolveLValueFuel (n+1) c r (.storage "_totalSupply")=
      pure (.storageField "_totalSupply",r) := by
    simp [Source.Expr.resolveLValueFuel]
  have load : r.loadStorageField c "_totalSupply"=.ok (.word (r.state.loadSlot 2)) := by
    unfold Runtime.loadStorageField
    rw [layout.supply]
    rfl
  have read : (ResolvedLValue.storageField "_totalSupply").read c r=.ok (.word (r.state.loadSlot 2)) := by
    simp [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind,Runtime.derefMemoryValue]
  have bad := overflowAdd c.checked _ amount oldFit valueFit large isChecked
  unfold updateExpr
  rw [Source.Expr.evalFuel,Inv32Guards.readWord _ _ _ _ _ quantity]
  simp only [liftOk,pureBind,resolve,read,bad]
  rfl

theorem incrementStatementOverflows (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount))
    (oldFit : r.state.loadSlot 2<R) (valueFit : amount<R) (large : R≤r.state.loadSlot 2+amount)
    (isChecked : c.checked=true) (layout : Layout c) :
    Source.Stmt.eval (n+1) t c r (.exprStmt (updateExpr .add))=pure (.reverted r .overflow) := by
  have evaluated : Source.Expr.eval c r (updateExpr .add)=_ :=
    incrementOverflows 3 c r amount quantity oldFit valueFit large isChecked layout
  rw [Source.Stmt.eval]
  dsimp only
  rw [evaluated]
  rfl
end Trading38.Update
