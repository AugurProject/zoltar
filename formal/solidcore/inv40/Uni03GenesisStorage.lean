import Uni03GenesisShape
import Inv08StorageRefCompound
open SolidCore.Solidity.Source Inv32Division Inv32Shapes
namespace Uni03.Genesis
inductive Counter | frozen | burned deriving DecidableEq
def counterName : Counter → String | .frozen => "frozenGenesisTheoreticalSupply" | .burned => "burnedGenesisAttoRep"
def counterSlot : Counter → Nat | .frozen => 2 | .burned => 6
def counterField (k : Counter) : StorageField := {name:=counterName k,slot:=counterSlot k,ty?:=some .uint256,layout?:=some (.scalar .uint256)}
private def fieldShape (k : Counter) : Pattern (Option StorageField) where
  value := some (counterField k)
  test | some ⟨name,slot,some .uint256,some (.scalar .uint256),false,0,32,false⟩ => name==counterName k && slot==counterSlot k | _ => false
  sound s h := by split at h <;> simp_all [counterField,wordBytes]
theorem counterRegistered (k : Counter) : model.core.context.storageField? (counterName k)=some (counterField k) := by
  apply (fieldShape k).sound
  cases k <;> native_decide

theorem counterLayout (c : Context) (fields : c.storageFields=model.core.context.storageFields) (k : Counter) :
    c.storageField? (counterName k)=some (counterField k) := by
  change c.storageFields.find? _=_
  rw [fields]
  exact counterRegistered k

theorem readCounter (c : Context) (r : Runtime) (k : Counter)
    (fields : c.storageFields=model.core.context.storageFields) :
    (ResolvedLValue.storageField (counterName k)).read c r=.ok (.word (r.state.loadSlot (counterSlot k))) := by
  have loaded : r.loadStorageField c (counterName k)=.ok (.word (r.state.loadSlot (counterSlot k))) := by
    unfold Runtime.loadStorageField
    rw [counterLayout c fields k]
    rfl
  simp [ResolvedLValue.read,ResolvedLValue.readRaw,loaded,Bind.bind,Except.bind,Runtime.derefMemoryValue]

theorem writeCounter (c : Context) (r : Runtime) (k : Counter) (value : Nat) (fit : value<R)
    (fields : c.storageFields=model.core.context.storageFields) :
    (ResolvedLValue.storageField (counterName k)).write c r (.word value)=
      .ok {r with state:=r.state.storeSlot (counterSlot k) value} := by
  have mat : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  change r.storeStorageFieldWithDeepClear c (counterName k) (.word value)=_
  unfold Runtime.storeStorageFieldWithDeepClear
  rw [counterLayout c fields k]
  simp only [counterField,mat,Bind.bind,Except.bind]
  unfold Runtime.storeStorageField
  rw [counterLayout c fields k]
  simp only [counterField,mat,Bind.bind,Except.bind]
  change Except.ok {r with state:=r.state.storeSlot (counterSlot k) (SolidCore.Solidity.Shared.norm value)}=_
  rw [show SolidCore.Solidity.Shared.norm value=value from Nat.mod_eq_of_lt fit]

#print axioms readCounter
#print axioms writeCounter
end Uni03.Genesis
