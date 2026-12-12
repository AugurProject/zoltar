import Inv08MainReleaseBounds
import Inv08StorageRefCompound
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainRelease
open MainExpiry MainPreview

theorem writeCursor (c : Context) (r : Runtime) (base value : Nat) (fit : value<R) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 4]).write c r (.word value)=
      .ok {r with state:=r.state.storeSlot (memberSlot base 2) value} := by
  simpa only [Nat.reduceMul,replaceFull,show normWord value=value from Nat.mod_eq_of_lt fit] using
    writePacked c r base 4 2 0 32 value fit (resolveCursor c r base)

theorem writeOutstanding (c : Context) (r : Runtime) (base value : Nat) (fit : value<R) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 3]).write c r (.word value)=
      .ok {r with state:=r.state.storeSlot (memberSlot base 1) value} := by
  simpa only [Nat.reduceMul,replaceFull,show normWord value=value from Nat.mod_eq_of_lt fit] using
    writePacked c r base 3 1 0 32 value fit (resolveOutstanding c r base)

theorem writeSettled (c : Context) (r : Runtime) (base id : Nat) (fit : id<2^48) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word 2]).write c r (.word id)=
      .ok {r with state:=settledState r.state base id} := by
  simpa only [Nat.reduceMul,settledState] using
    writePacked c r base 2 0 12 6 id (lt_trans fit (by decide)) (resolveSettled c r base)

theorem readAt (c : Context) (r : Runtime) (base i value : Nat)
    (load : r.loadStorageBasePath c (.slot base scheduleLayout) [.word i]=.ok (.word value)) :
    (ResolvedLValue.storageSlotPath base scheduleLayout [.word i]).read c r=.ok (.word value) := by
  simp [ResolvedLValue.read,ResolvedLValue.readRaw,load,Bind.bind,Except.bind,Runtime.derefMemoryValue]

end Inv08.MainRelease
