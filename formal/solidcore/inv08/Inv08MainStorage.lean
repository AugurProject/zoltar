import Inv08MainSearchShape
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainExpiry

abbrev packed (offset bytes : Nat) := StorageLayout.packedScalar offset bytes false .uint256
def expiryLayout := StorageLayout.struct [packed 0 6,packed 0 32,packed 0 32]
def scheduleLayout := StorageLayout.struct [packed 0 6,packed 6 6,packed 12 6,
  packed 0 32,packed 0 32,.mapping .uint256 expiryLayout]
theorem scheduleSpan : scheduleLayout.slotSpan=4 := by native_decide

def schedulesField : StorageField :=
  {name:="schedules",slot:=1,layout?:=some (.fixedArray 2 scheduleLayout)}

private def schedulesCheck : Option StorageField → Bool
  | some ⟨"schedules",1,none,some (.fixedArray 2 (.struct [
      .packedScalar 0 6 false .uint256,.packedScalar 6 6 false .uint256,.packedScalar 12 6 false .uint256,
      .packedScalar 0 32 false .uint256,.packedScalar 0 32 false .uint256,
      .mapping .uint256 (.struct [.packedScalar 0 6 false .uint256,.packedScalar 0 32 false .uint256,
        .packedScalar 0 32 false .uint256])])),false,0,32,false⟩ => true
  | _ => false

theorem schedulesRegistered : model.core.context.storageField? "schedules"=some schedulesField := by
  have h : schedulesCheck (model.core.context.storageField? "schedules") := by native_decide
  generalize model.core.context.storageField? "schedules"=field at *
  unfold schedulesCheck at h
  split at h <;> first | rfl | contradiction

def memberSlot (slot offset : Nat) := normWord (SolidCore.Solidity.Shared.norm slot+offset)
def recordSlot (base id : Nat) := mappingStorageSlot (memberSlot base 3) id
def endAt (state : State) (base id : Nat) := wordBitRange 0 48 (state.loadSlot (memberSlot (recordSlot base id) 0))
def latestAt (state : State) (base : Nat) := wordBitRange 48 48 (state.loadSlot (memberSlot base 0))
def settledAt (state : State) (base : Nat) := wordBitRange 96 48 (state.loadSlot (memberSlot base 0))
def scheduleRef (base : Nat) := Value.storageSlotRef base scheduleLayout

theorem resolveLatest (c : Context) (r : Runtime) (base : Nat) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 1]=
      .ok (memberSlot base 0,packed 6 6) := by
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,scheduleLayout,
    Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem resolveSettled (c : Context) (r : Runtime) (base : Nat) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 2]=
      .ok (memberSlot base 0,packed 12 6) := by
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,scheduleLayout,
    Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem loadLatest (c : Context) (r : Runtime) (base : Nat) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 1]=.ok (.word (latestAt r.state base)) := by
  rw [Runtime.loadStorageBasePath,resolveLatest]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,latestAt,Bind.bind,Except.bind]

theorem loadSettled (c : Context) (r : Runtime) (base : Nat) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 2]=.ok (.word (settledAt r.state base)) := by
  rw [Runtime.loadStorageBasePath,resolveSettled]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,settledAt,Bind.bind,Except.bind]

theorem loadEnd (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id,.word 0]=.ok (.word (endAt r.state base id)) := by
  have key : mappingStorageSlotForKey (memberSlot base 3) .uint256 (.word id)=.ok (recordSlot base id) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show SolidCore.Solidity.Shared.norm id=id from Nat.mod_eq_of_lt fit,recordSlot,Bind.bind,Except.bind]
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    scheduleLayout,expiryLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,key,
    State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,endAt]
  dsimp only [memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size] at key
  rw [key]
  simp [State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,wordBitRange,SolidCore.Solidity.Shared.norm]

theorem fieldFits (state : State) (base : Nat) : latestAt state base<2^48 ∧ settledAt state base<2^48 := by
  have small (value offset : Nat) : wordBitRange offset 48 value<2^48 := by
    change SolidCore.Solidity.Shared.norm (_%2^48)<2^48
    have bound := Nat.mod_lt (SolidCore.Solidity.Shared.norm value/2^offset) (by decide : 0<2^48)
    rwa [show SolidCore.Solidity.Shared.norm (SolidCore.Solidity.Shared.norm value/2^offset%2^48)=
      SolidCore.Solidity.Shared.norm value/2^offset%2^48 from Nat.mod_eq_of_lt (lt_trans bound (by decide))]
  exact ⟨small _ _,small _ _⟩

theorem endFits (state : State) (base id : Nat) : endAt state base id<2^48 := by
  change SolidCore.Solidity.Shared.norm (_%2^48)<2^48
  have small (value : Nat) : SolidCore.Solidity.Shared.norm (value%2^48)<2^48 := by
    have bound := Nat.mod_lt value (by decide : 0<2^48)
    rwa [show SolidCore.Solidity.Shared.norm (value%2^48)=value%2^48 from Nat.mod_eq_of_lt (lt_trans bound (by decide))]
  exact small _

#print axioms schedulesRegistered
#print axioms loadEnd
end Inv08.MainExpiry
