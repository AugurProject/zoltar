import Inv08MainFundingShape
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Inv08.MainFunding
open MainExpiry MainPreview

structure Record where
  ending : Nat
  rate : Nat
  weight : Nat
def Record.words (e : Record) : List Source.Value := [.word e.ending,.word e.rate,.word e.weight]
def priorRecord (state : State) (base id : Nat) : Record :=
  ⟨endAt state base id,recordRate state base id,recordWeight state base id⟩

theorem resolveRecord (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.resolveStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id]=
      .ok (recordSlot base id,expiryLayout) := by
  have key : mappingStorageSlotForKey (memberSlot base 3) .uint256 (.word id)=.ok (recordSlot base id) := by
    simp [mappingStorageSlotForKey,coerceMappingKeyWordAs,Value.forceAbiLazy,Ty.coerceValue?,Value.asStorageWord?,
      show SolidCore.Solidity.Shared.norm id=id from Nat.mod_eq_of_lt fit,recordSlot,Bind.bind,Except.bind]
  norm_num [Runtime.resolveStorageBasePath,Runtime.storageBaseAnchor,State.resolveStoragePathSlot,
    scheduleLayout,Value.expectWord,structFieldStorageSlot?,StorageLayouts.fieldOffsetAndLayout?,StorageLayouts.fieldOffsetAndLayoutFrom?,
    StorageLayout.cursorStep,StorageLayoutCursor.align,packed,memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size,wordModulus,wordBytes,Bind.bind,Except.bind]
  dsimp only [memberSlot,SolidCore.Solidity.Shared.norm,SolidCore.Solidity.Shared.wordModulus,EvmYul.UInt256.size] at key
  rw [key]

theorem loadRecord (c : Context) (r : Runtime) (base id : Nat) (fit : id<R) :
    r.loadStorageBasePath c (.slot base scheduleLayout) [.word 5,.word id]=
      .ok (.tuple (priorRecord r.state base id).words) := by
  rw [Runtime.loadStorageBasePath,resolveRecord c r base id fit]
  norm_num [State.loadStorageLayoutAt,State.loadStorageLayoutAtFuel,State.loadStructSlotsFuel,
    StorageLayout.depth,expiryLayout,packed,priorRecord,Record.words,endAt,recordRate,recordWeight,
    StorageLayout.cursorStep,StorageLayoutCursor.align,wordBytes,packedStorageValueFromWord?,Ty.storageValueFromWord?,
    memberSlot,normWord,Shared.norm,Shared.wordModulus,EvmYul.UInt256.size,Bind.bind,Except.bind]

def allocated (r : Runtime) (e : Record) := (r.allocMemory (.tuple e.words)).1
def snapshot (r : Runtime) (e : Record) := (allocated r e).declareLocal "previous" (.memoryRef r.nextMemory)

structure Snapshot (r : Runtime) (e : Record) : Prop where
  pointer : ∃ id, r.lookupLocal? "previous"=some (.memoryRef id) ∧ r.loadMemory? id=some (.tuple e.words)

theorem snapRead (r : Runtime) (e : Record) : Snapshot (snapshot r e) e := by
  refine ⟨r.nextMemory,?_,?_⟩
  · cases h : r.locals <;> simp [snapshot,allocated,Runtime.allocMemory,Runtime.declareLocal,Runtime.lookupLocal?,
      LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h]
  · change ((r.memory.insert r.nextMemory (.tuple e.words))[r.nextMemory]?)=_
    exact Std.HashMap.getElem?_insert_self

end Inv08.MainFunding
