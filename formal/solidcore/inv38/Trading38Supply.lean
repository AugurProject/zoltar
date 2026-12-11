import Trading38Mapping
import Inv32QuoteExpr
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38

theorem Layout.withChecked (c : Context) (layout : Layout c) (checked : Bool) : Layout {c with checked:=checked} :=
  ⟨layout.balances,layout.supply,layout.transfer⟩

namespace Update

def zeroTest (name : String) : Source.Expr := .binary .eq (.var name) (.word 0)
def updateExpr (op : Source.BinaryOp) : Source.Expr :=
  .assignment (some op) (some (.uint 256)) (.storage "_totalSupply") (.var "value")

theorem zeroResult (c : Context) (r : Runtime) (name : String) (value : Nat)
    (fit : value<R) (localValue : r.lookupLocal? name=some (.word value)) :
    (zeroTest name).eval c r=pure (.word (boolWord (value=0)),r) := by
  have h := Inv32WideGuards.eqWord c.checked value 0 fit (by decide)
  have operation : Source.BinaryOp.apply c.checked .eq (.word value) (.word 0)=.ok (.word (boolWord (value=0))) := by
    by_cases zero : value=0 <;> simpa [zero,boolWord] using h
  exact Inv32Eval.binary 3 c r .eq (by intro h;cases h) (by intro h;cases h) _ _ _ _ _
    (Inv32Guards.readWord 2 _ _ _ _ localValue) (by rw [Source.Expr.evalFuel];rfl) operation

theorem increment (c : Context) (r : Runtime) (amount fuel : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (fit : r.state.loadSlot 2+amount<R) (layout : Layout c) :
    (updateExpr .add).evalFuel (fuel+2) c r=
      pure (.word (r.state.loadSlot 2+amount),{r with state:=r.state.storeSlot 2 (r.state.loadSlot 2+amount)}) :=
  Inv39.WordField.compound _ _ supplyField _ _ _ _ .add layout.supply fit
    (Inv32Guards.readWord _ _ _ _ _ quantity) (Inv40.addWords _ _ _ fit)

theorem decrement (c : Context) (r : Runtime) (amount fuel : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (enough : amount≤r.state.loadSlot 2)
    (fit : r.state.loadSlot 2<R) (layout : Layout c) :
    (updateExpr .sub).evalFuel (fuel+2) c r=
      pure (.word (r.state.loadSlot 2-amount),{r with state:=r.state.storeSlot 2 (r.state.loadSlot 2-amount)}) :=
  Inv39.WordField.compound _ _ supplyField _ _ _ _ .sub layout.supply (Nat.lt_of_le_of_lt (Nat.sub_le _ _) fit)
    (Inv32Guards.readWord _ _ _ _ _ quantity)
    (Inv32QuoteExpr.subWord _ _ _ fit (Nat.lt_of_le_of_lt enough fit) enough)

theorem incrementStatement (c : Context) (r : Runtime) (table : FunctionTable) (fuel amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (fit : r.state.loadSlot 2+amount<R) (layout : Layout c) :
    Stmt.eval (fuel+1) table c r (.exprStmt (updateExpr .add))=
      pure (.normal {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2+amount)}) := by
  have evaluated : (updateExpr .add).eval c r=_ := increment c r amount 3 quantity fit layout
  rw [Stmt.eval]
  simp only [evaluated]
  rfl

theorem decrementStatement (c : Context) (r : Runtime) (table : FunctionTable) (fuel amount : Nat)
    (quantity : r.lookupLocal? "value"=some (.word amount)) (enough : amount≤r.state.loadSlot 2)
    (fit : r.state.loadSlot 2<R) (layout : Layout c) :
    Stmt.eval (fuel+1) table c r (.exprStmt (updateExpr .sub))=
      pure (.normal {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2-amount)}) := by
  have evaluated : (updateExpr .sub).eval c r=_ := decrement c r amount 3 quantity enough fit layout
  rw [Stmt.eval]
  simp only [evaluated]
  rfl
end Update
end Trading38
