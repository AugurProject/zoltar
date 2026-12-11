import Trading38ReinitRead
import Inv39BalanceSlots
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Reinit
def entered (r : Runtime) : Runtime :=
  {r with state:=r.state.storeFieldWord flagField 1}

theorem writeFlag (c : Context) (r : Runtime) (layout : FlagLayout c) :
    r.storeStorageField c "entered" (.word 1)=.ok (entered r) := by
  unfold Runtime.storeStorageField
  rw [layout]
  simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,
    Runtime.derefMemoryValueWithFuel,flagField,coerceStorageWordAs,Ty.coerceValue?,
    Value.forceAbiLazy,Value.asStorageWord?,wordEq,Bind.bind,Except.bind,entered]
  rw [show Shared.norm 1=1 from by decide]

theorem enteredSupply (r : Runtime) : (entered r).state.loadSlot 2=r.state.loadSlot 2 := by
  change (r.state.storeSlot 6 _).loadSlot 2=_
  rw [Inv39.loadAfterWrite]
  have apart : Shared.norm 6≠Shared.norm 2 := by decide
  rw [ite_eq_right apart]
end Trading38.Reinit
