import Inv08MainStorage
open SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainExpiry
def recordRate (state : State) (base id : Nat) := wordBitRange 0 256 (state.loadSlot (memberSlot (recordSlot base id) 1))

theorem loadRate (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id,.word 1]=.ok (.word (recordRate r.state base id)) := by
  have key : mappingStorageSlotForKey (memberSlot base 3) .uint256 (.word id)=.ok (recordSlot base id) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show SolidCore.Solidity.Shared.norm id=id from Nat.mod_eq_of_lt fit,recordSlot,Bind.bind,Except.bind]
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    scheduleLayout,expiryLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,key,
    State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,recordRate]
  dsimp only [memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size] at key
  rw [key]
  simp [State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,wordBitRange,SolidCore.Solidity.Shared.norm]

def recordWeight (state : State) (base id : Nat) := wordBitRange 0 256 (state.loadSlot (memberSlot (recordSlot base id) 2))

theorem loadWeight (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id,.word 2]=.ok (.word (recordWeight r.state base id)) := by
  have key : mappingStorageSlotForKey (memberSlot base 3) .uint256 (.word id)=.ok (recordSlot base id) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show SolidCore.Solidity.Shared.norm id=id from Nat.mod_eq_of_lt fit,recordSlot,Bind.bind,Except.bind]
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    scheduleLayout,expiryLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,key,
    State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,recordWeight]
  dsimp only [memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size] at key
  rw [key]
  simp [State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,wordBitRange,SolidCore.Solidity.Shared.norm]

theorem bindRecord (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.bindStorageRef c (.slot base scheduleLayout) [.word 5,.word id]=
      .ok (.storageSlotRef (recordSlot base id) expiryLayout) := by
  have key : mappingStorageSlotForKey (memberSlot base 3) .uint256 (.word id)=.ok (recordSlot base id) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show SolidCore.Solidity.Shared.norm id=id from Nat.mod_eq_of_lt fit,recordSlot,Bind.bind,Except.bind]
  norm_num [Runtime.bindStorageRef,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    scheduleLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]
  dsimp only [memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size] at key
  rw [key]

theorem loadRateRef (c : Context) (r : Runtime) (base id : Nat) :
    r.loadStorageBasePath c (.slot (recordSlot base id) expiryLayout) [.word 1]=
      .ok (.word (recordRate r.state base id)) := by
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    expiryLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,
    State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,recordRate,wordBitRange]

theorem loadWeightRef (c : Context) (r : Runtime) (base id : Nat) :
    r.loadStorageBasePath c (.slot (recordSlot base id) expiryLayout) [.word 2]=
      .ok (.word (recordWeight r.state base id)) := by
  norm_num [Runtime.loadStorageBasePath,Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    expiryLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind,
    State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packedStorageValueFromWord?,Ty.storageValueFromWord?,recordWeight,wordBitRange]

end Inv08.MainExpiry
