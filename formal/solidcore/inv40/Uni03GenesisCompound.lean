import Uni03GenesisStorage
open SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis

theorem counterStatement (fuel : Nat) (c : Context) (r : Runtime) (k : Counter) (op : BinaryOp) (amount value : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (fit : value<R)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (applied : op.apply c.checked (.word (r.state.loadSlot (counterSlot k))) (.word amount)=.ok (.word value)) :
    Stmt.eval (fuel+1) model.core.table c r (.exprStmt (.assignment (some op) (some (.uint 256))
      (.storage (counterName k)) (.var "amountAttoRep")))=
      pure (.normal {r with state:=r.state.storeSlot (counterSlot k) value}) := by
  have resolve : Expr.resolveLValueFuel 4 c r (.storage (counterName k))=
      pure (ResolvedLValue.storageField (counterName k),r) := by
    rw [Expr.resolveLValueFuel.eq_def]
  have evaluated := Inv08.RefCompound.compound c r {r with state:=r.state.storeSlot (counterSlot k) value} 3
    (r.state.loadSlot (counterSlot k)) amount value (.storage (counterName k)) (.var "amountAttoRep")
    (.storageField (counterName k)) op fit (Inv32Guards.readWord 3 c r _ _ look) resolve
    (readCounter c r k fields) applied (writeCounter c r k value fit fields)
  have expression : Expr.eval c r (.assignment (some op) (some (.uint 256)) (.storage (counterName k)) (.var "amountAttoRep"))=
      pure (.word value,{r with state:=r.state.storeSlot (counterSlot k) value}) := evaluated
  rw [Stmt.eval]
  dsimp only
  rw [expression]
  rfl

theorem frozenStatement (fuel : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (fit : r.state.loadSlot 2<R) (enough : amount≤r.state.loadSlot 2)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount)) :
    Stmt.eval (fuel+1) model.core.table c r (update Inv32Shapes.BinaryOp_sub "frozenGenesisTheoreticalSupply").value=
      pure (.normal {r with state:=r.state.storeSlot 2 (r.state.loadSlot 2-amount)}) :=
  counterStatement fuel c r .frozen .sub amount _ fields
    (lt_of_le_of_lt (Nat.sub_le ..) fit) look
    (Inv32QuoteExpr.subWord c.checked _ _ fit (lt_of_le_of_lt enough fit) enough)

theorem burnedStatement (fuel : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (fit : r.state.loadSlot 6+amount<R)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount)) :
    Stmt.eval (fuel+1) model.core.table c r (update Inv32Shapes.BinaryOp_add "burnedGenesisAttoRep").value=
      pure (.normal {r with state:=r.state.storeSlot 6 (r.state.loadSlot 6+amount)}) :=
  counterStatement fuel c r .burned .add amount _ fields fit look (Inv40.addWords c.checked _ _ fit)

#print axioms frozenStatement
#print axioms burnedStatement
end Uni03.Genesis
