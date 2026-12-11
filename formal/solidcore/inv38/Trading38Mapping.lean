import Trading38Bindings
import Trading38Books
import Inv40Evaluation
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38
private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl
private theorem liftOk {α : Type} (value : α) :
    (liftM (.ok value : Except RevertData α) : SolI α)=pure value := rfl
private theorem mappingKey (account : Nat) :
    mappingStorageSlotForKey 0 .address (.word account)=.ok (balanceSlot account) := by
  simp [balanceSlot,mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Source.Ty.coerceValue?,
    Value.asStorageWord?,Bind.bind,Except.bind]

theorem readBalance (c : Context) (r : Runtime) (account : Nat) (layout : Layout c) :
    r.loadStorageIndex c "_balances" (.word account)=.ok (.word (r.state.loadSlot (balanceSlot account))) := by
  unfold Runtime.loadStorageIndex
  rw [layout.balances]
  simp only [Bind.bind,Except.bind,balanceField,mappingKey]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,loadStorageWordAs,Source.Ty.storageValueFromWord?]

theorem writeBalance (c : Context) (r : Runtime) (account value : Nat) (fit : value<R) (layout : Layout c) :
    r.storeStorageIndexWithDeepClear c "_balances" (.word account) (.word value)=
      .ok {r with state:=r.state.storeSlot (balanceSlot account) value} := by
  have mat : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  unfold Runtime.storeStorageIndexWithDeepClear
  rw [layout.balances]
  simp only [Bind.bind,Except.bind,balanceField,mat,mappingKey]
  change Except.ok {r with state:=r.state.storeSlot (balanceSlot account) (Shared.norm value)}=_
  rw [show Shared.norm value=value from Nat.mod_eq_of_lt fit]

theorem readMapping (c : Context) (r : Runtime) (name : String) (account fuel : Nat)
    (localValue : r.lookupLocal? name=some (.word account)) (layout : Layout c) :
    (.storageIndex "_balances" (.var name) : Source.Expr).evalFuel (fuel+2) c r=
      pure (.word (r.state.loadSlot (balanceSlot account)),r) := by
  unfold Expr.storageIndex
  rw [Expr.evalFuel]
  simp only [Inv32Guards.readWord _ _ _ _ _ localValue,Bind.bind,ib,readBalance _ _ _ layout,liftOk]

theorem resolveMapping (c : Context) (r : Runtime) (name : String) (account fuel : Nat)
    (localValue : r.lookupLocal? name=some (.word account)) :
    Expr.resolveLValueFuel (fuel+2) c r (.storageIndex "_balances" (.var name))=
      pure (.storageIndex "_balances" (.word account),r) := by
  simp only [Expr.resolveLValueFuel,Inv32Guards.readWord _ _ _ _ _ localValue,Bind.bind,ib]

theorem creditMapping (c : Context) (r : Runtime) (account amount fuel : Nat)
    (recipient : r.lookupLocal? "to"=some (.word account)) (quantity : r.lookupLocal? "value"=some (.word amount))
    (fit : r.state.loadSlot (balanceSlot account)+amount<R) (layout : Layout c) :
    let value := r.state.loadSlot (balanceSlot account)+amount
    (Expr.assignment (some .add) (some (.uint 256)) (.storageIndex "_balances" (.var "to")) (.var "value")).evalFuel
      (fuel+3) c r=pure (.word value,{r with state:=r.state.storeSlot (balanceSlot account) value}) := by
  dsimp only
  have read : (ResolvedLValue.storageIndex "_balances" (.word account)).read c r=
      .ok (.word (r.state.loadSlot (balanceSlot account))) := by
    simp [ResolvedLValue.read,ResolvedLValue.readRaw,readBalance _ _ _ layout,Bind.bind,Except.bind,Runtime.derefMemoryValue]
  have store : (ResolvedLValue.storageIndex "_balances" (.word account)).write c r
      (.word (r.state.loadSlot (balanceSlot account)+amount))=
      .ok {r with state:=r.state.storeSlot (balanceSlot account) (r.state.loadSlot (balanceSlot account)+amount)} :=
    writeBalance _ _ _ _ fit layout
  rw [Expr.evalFuel]
  simp only [Inv32Guards.readWord _ _ _ _ _ quantity,resolveMapping _ _ _ _ _ recipient,read,Bind.bind,ib,
    liftOk,Inv40.addWords _ _ _ fit,ValueCleanup.apply,Inv32Guards.cleanupWord _ _ fit,store]
end Trading38
