import Uni03GenesisBranch
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni03.Genesis
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl
private theorem liftOk {α : Type} (value : α) : (liftM (Except.ok value : Except RevertData α) : SolI α)=pure value := rfl

theorem counterStatementRevert (fuel : Nat) (c : Context) (r : Runtime) (k : Counter) (op : Source.BinaryOp) (amount : Nat) (err : RevertData)
    (fields : c.storageFields=model.core.context.storageFields)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount))
    (applied : op.apply c.checked (.word (r.state.loadSlot (counterSlot k))) (.word amount)=.error err) :
    Stmt.eval (fuel+1) model.core.table c r (.exprStmt (.assignment (some op) (some (.uint 256))
      (.storage (counterName k)) (.var "amountAttoRep")))=pure (.reverted r err) := by
  have resolve : Expr.resolveLValueFuel 4 c r (.storage (counterName k))=
      pure (ResolvedLValue.storageField (counterName k),r) := by
    rw [Expr.resolveLValueFuel.eq_def]
  have expression : Expr.eval c r (.assignment (some op) (some (.uint 256)) (.storage (counterName k)) (.var "amountAttoRep"))=
      SolI.ofExcept (.error err) := by
    change Expr.evalFuel 5 c r (.assignment (some op) (some (.uint 256)) (.storage (counterName k)) (.var "amountAttoRep"))=_
    rw [Expr.evalFuel,Inv32Guards.readWord 3 c r _ _ look]
    simp only [liftOk,pb,resolve,readCounter c r k fields,applied]
    rfl
  rw [Stmt.eval]
  dsimp only
  rw [expression]
  rfl

theorem subUnderflow (old amount : Nat) (O : old<R) (A : amount<R) (insufficient : old<amount) :
    Source.BinaryOp.apply true .sub (.word old) (.word amount)=.error RevertData.overflow := by
  have fail : checkedSub true old amount=.error RevertData.overflow := by
    simp [checkedSub,show Shared.norm old=old from Nat.mod_eq_of_lt O,
      show Shared.norm amount=amount from Nat.mod_eq_of_lt A,insufficient]
  simp [Source.BinaryOp.apply,Value.forceAbiLazy,Source.BinaryOp.preservesFixedBytesWidth,
    Source.BinaryOp.applyWord,fail,Bind.bind,Except.bind]

theorem addOverflow (old amount : Nat) (O : old<R) (A : amount<R) (overflow : R≤old+amount) :
    Source.BinaryOp.apply true .add (.word old) (.word amount)=.error RevertData.overflow := by
  have fail : checkedAdd true old amount=.error RevertData.overflow := by
    simp [checkedAdd,show Shared.norm old=old from Nat.mod_eq_of_lt O,
      show Shared.norm amount=amount from Nat.mod_eq_of_lt A,show wordModulus=R from rfl,overflow]
  simp [Source.BinaryOp.apply,Value.forceAbiLazy,Source.BinaryOp.preservesFixedBytesWidth,
    Source.BinaryOp.applyWord,fail,Bind.bind,Except.bind]

theorem frozenRevert (fuel : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (fit : r.state.loadSlot 2<R) (A : amount<R) (insufficient : r.state.loadSlot 2<amount)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount)) :
    Stmt.eval (fuel+1) model.core.table c r (update Inv32Shapes.BinaryOp_sub "frozenGenesisTheoreticalSupply").value=
      pure (.reverted r RevertData.overflow) := by
  apply counterStatementRevert fuel c r .frozen .sub amount _ fields look
  rw [checked]
  exact subUnderflow _ _ fit A insufficient

theorem burnedRevert (fuel : Nat) (c : Context) (r : Runtime) (amount : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (checked : c.checked=true)
    (fit : r.state.loadSlot 6<R) (A : amount<R) (overflow : R≤r.state.loadSlot 6+amount)
    (look : r.lookupLocal? "amountAttoRep"=some (.word amount)) :
    Stmt.eval (fuel+1) model.core.table c r (update Inv32Shapes.BinaryOp_add "burnedGenesisAttoRep").value=
      pure (.reverted r RevertData.overflow) := by
  apply counterStatementRevert fuel c r .burned .add amount _ fields look
  rw [checked]
  exact addOverflow _ _ fit A overflow

#print axioms frozenRevert
#print axioms burnedRevert
end Uni03.Genesis
