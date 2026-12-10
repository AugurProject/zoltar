import Inv08MainPreviewStorage
import Inv08PackedWriteMath
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

def outstandingAt (state : State) (base : Nat) := wordBitRange 0 256 (state.loadSlot (memberSlot base 1))
def creditState (state : State) (base amount : Nat) := state.storeSlot (memberSlot base 2)
  (cursorAt state base+amount*durationAt state base)
def debitState (state : State) (base amount : Nat) := state.storeSlot (memberSlot base 1) (outstandingAt state base-amount)
def settledState (state : State) (base id : Nat) := state.storeSlot (memberSlot base 0)
  (wordReplaceBitRange 96 48 (state.loadSlot (memberSlot base 0)) id)
def releaseState (state : State) (base amount id : Nat) := settledState (debitState (creditState state base amount) base amount) base id

theorem resolveOutstanding (c : Context) (r : Runtime) (base : Nat) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 3]=
      .ok (memberSlot base 1,packed 0 32) := by
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,scheduleLayout,
    Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]

theorem loadOutstanding (c : Context) (r : Runtime) (base : Nat) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 3]=.ok (.word (outstandingAt r.state base)) := by
  rw [Runtime.loadStorageBasePath,resolveOutstanding]
  simp [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,StorageLayout.depth,packed,
    packedStorageValueFromWord?,Ty.storageValueFromWord?,outstandingAt,Bind.bind,Except.bind]

theorem replaceFull (raw value : Nat) : wordReplaceBitRange 0 256 raw value=normWord value := by
  simp [wordReplaceBitRange,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,normWord]

theorem writePacked (c : Context) (r : Runtime) (base i offset byteOffset bytes value : Nat)
    (fit : value<R)
    (resolve : r.resolveStorageBasePath c (.slot base scheduleLayout) [.word i]=
      .ok (memberSlot base offset,packed byteOffset bytes)) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word i]).write c r (.word value)=
      .ok {r with state:=(r.state.storeSlot (memberSlot base offset)
        (wordReplaceBitRange (byteOffset*8) (bytes*8) (r.state.loadSlot (memberSlot base offset)) value))} := by
  have materialized : r.storageMaterializedValue (.word value)=.ok (.word value) := by
    simp [Runtime.storageMaterializedValue,Runtime.derefMemoryValueDeep,Runtime.derefMemoryValueWithFuel]
  have conv : coerceStorageWordAs .uint256 (.word value)=.ok value := by
    simp [coerceStorageWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show Shared.norm value=value from Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]
  change r.storeStorageBasePathWithDeepClear c (.slot base scheduleLayout) [.word i] (.word value)=_
  unfold Runtime.storeStorageBasePathWithDeepClear
  rw [materialized]
  simp only [Bind.bind,Except.bind,resolve]
  simp [State.storeStorageLayoutAtWithDeepClear,StorageLayout.clearDepth,packed,
    State.storeStorageLayoutAtWithDeepClearFuelMode,State.storeStorageLayoutAt,conv,Bind.bind,Except.bind]

end Inv08.MainRelease
