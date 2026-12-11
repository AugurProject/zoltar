import Inv08MainFundingStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

def storeMember (state : State) (slot i value : Nat) : State :=
  let dest := memberSlot slot i
  state.storeSlot dest (wordReplaceBitRange 0 (if i=0 then 48 else 256) (state.loadSlot dest) (Shared.norm value))
def install (state : State) (slot : Nat) (e : Record) : State :=
  storeMember (storeMember (storeMember state slot 0 e.ending) slot 1 e.rate) slot 2 e.weight

theorem tupleWrite (state : State) (slot : Nat) (e : Record) :
    state.storeStorageLayoutAtWithDeepClear slot expiryLayout (.tuple e.words)=.ok (install state slot e) := by
  have depth : expiryLayout.clearDepth=2 := by native_decide
  rw [State.storeStorageLayoutAtWithDeepClear,depth]
  simp [expiryLayout,packed,Record.words,State.storeStorageLayoutAtWithDeepClearFuelMode,
    State.storeStorageLayoutAt,List.foldlM,coerceStorageWordAs,Value.forceAbiLazy,
    Ty.coerceValue?,Value.asStorageWord?,StorageLayout.cursorStep,wordBytes,
    Bind.bind,Except.bind,Pure.pure,Except.pure,install,storeMember,memberSlot]

theorem storeRecord (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) (e : Record) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 5,.word id]).write c r (.tuple e.words)=
      .ok {r with state:=install r.state (recordSlot base id) e} := by
  have materialized : r.storageMaterializedValue (.tuple e.words)=.ok (.tuple e.words) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel,
      Runtime.derefMemoryValuesWithFuel,Record.words,Bind.bind,Except.bind]
  change r.storeStorageBasePathWithDeepClear c (.slot base scheduleLayout) [.word 5,.word id] (.tuple e.words)=_
  unfold Runtime.storeStorageBasePathWithDeepClear
  rw [materialized,resolveRecord c r base id fit]
  simp [tupleWrite,Bind.bind,Except.bind]

end Inv08.MainFunding
