import PrefixOperands

set_option autoImplicit false
set_option maxRecDepth 16384
set_option maxHeartbeats 600000

namespace Inv54.PrefixExecution

open SolidCore.Solidity hiding Word Expr
open SolidCore.Solidity.Source hiding Word
open Inv54.BidPrefix Inv54.QuoteRead Inv51.Storage

def rootMetadata : StorageField :=
  { name := "root", slot := 18, ty? := some .uint256,
    layout? := some (.scalar .uint256), packedBytes := 12 }

def bidLayout : StorageLayout := .struct
  [.packedScalar 0 20 false .address, .packedScalar 20 1 false .bool,
   .packedScalar 21 1 false .bool, .packedScalar 0 32 false .uint256,
   .packedScalar 0 32 false .uint256]

def nodeLayout : StorageLayout := .struct
  [.packedScalar 0 12 false .uint256, .packedScalar 12 12 false .uint256,
   .packedScalar 24 1 false .uint256, .packedScalar 0 16 false .uint256,
   .packedScalar 16 16 false .uint256, .packedScalar 0 16 false .uint256,
   .packedScalar 16 16 false .uint256]

def bidsMetadata : StorageField :=
  { name := "bids", slot := 15, layout? := some (.mapping .uint256 bidLayout) }

def nodesMetadata : StorageField :=
  { name := "nodes", slot := 17, layout? := some (.mapping .uint256 nodeLayout) }

theorem load_root (context : Context) (runtime : Runtime)
    (metadata : context.storageField? "root" = some rootMetadata) :
    runtime.loadStorageField context "root" = .ok (.word (rootId (stateMemory runtime.state)).toNat) := by
  unfold Runtime.loadStorageField
  rw [metadata]
  exact congrArg (fun word => Except.ok (Value.word word))
    (packed_field_exact runtime.state (BitVec.ofNat 256 18) rootField (by decide) (by decide))

private theorem load_packed (state : State) (atSlot offset bytes : Nat) :
    state.loadStorageLayoutAt atSlot (.packedScalar offset bytes false .uint256) =
      .ok (.word (wordBitRange (offset * 8) (bytes * 8) (state.loadSlot atSlot))) := by
  rw [State.loadStorageLayoutAt, State.loadStorageLayoutAtFuel]
  rfl

private theorem slot_with_offset (hash offset : Nat) :
    Shared.norm (Shared.norm hash + offset) =
      (BitVec.ofNat 256 hash + BitVec.ofNat 256 offset).toNat := by
  simp only [BitVec.toNat_add, BitVec.toNat_ofNat]
  exact (Nat.mod_add_mod _ _ _).trans (Nat.add_mod _ _ _)

private theorem load_member (state : State) (slot : Nat) (id : Id)
    (slotFits : slot < 2^256) (layout : StorageLayout) (index : Nat) (field : Field) (offset bytes : Nat)
    (positive : 0 < field.width) (width : field.width ≤ 256)
    (off : offset * 8 = field.offset) (len : bytes * 8 = field.width)
    (select : ∀ base, State.resolveStoragePathSlot state base layout [.word index] =
      .ok (Shared.norm (Shared.norm base + field.slot), .packedScalar offset bytes false .uint256)) :
    (do
      let (address, memberLayout) ← State.resolveStoragePathSlot state slot
        (.mapping .uint256 layout) [.word id.toNat, .word index]
      state.loadStorageLayoutAt address memberLayout) =
    .ok (.word (readField field (stateMemory state
      (mappingBase (id.zeroExtend 256) (BitVec.ofNat 256 slot) + BitVec.ofNat 256 field.slot))).toNat) := by
  have key : mappingStorageSlotForKey slot .uint256 (.word id.toNat) =
      .ok (mappingStorageSlot slot id.toNat) := by
    change Except.ok (mappingStorageSlot slot (Shared.norm id.toNat)) = _
    rw [show Shared.norm id.toNat = id.toNat from Nat.mod_eq_of_lt (cursor_small id)]
  rw [State.resolveStoragePathSlot, key]
  change (do let (address, memberLayout) ← State.resolveStoragePathSlot state
                (mappingStorageSlot slot id.toNat) layout [.word index]
             state.loadStorageLayoutAt address memberLayout) = _
  rw [select]
  let cell := mappingBase (id.zeroExtend 256) (BitVec.ofNat 256 slot) + BitVec.ofNat 256 field.slot
  have address : Shared.norm (Shared.norm (mappingStorageSlot slot id.toNat) + field.slot) =
      cell.toNat := by
    have slotWord : (BitVec.ofNat 256 slot).toNat = slot := Nat.mod_eq_of_lt slotFits
    have idWord : (id.zeroExtend 256).toNat = id.toNat := by
      simp only [BitVec.zeroExtend, BitVec.toNat_setWidth]
      exact Nat.mod_eq_of_lt (cursor_small id)
    unfold cell mappingBase
    rw [slotWord, idWord]
    exact slot_with_offset _ _
  calc
    _ = state.loadStorageLayoutAt
          (Shared.norm (Shared.norm (mappingStorageSlot slot id.toNat) + field.slot))
          (.packedScalar offset bytes false .uint256) := rfl
    _ = state.loadStorageLayoutAt cell.toNat (.packedScalar offset bytes false .uint256) :=
      congrArg (fun addr => state.loadStorageLayoutAt addr _) address
    _ = _ := by
      rw [load_packed, off, len, packed_field_exact state cell field positive width]

private theorem load_mapping_member (context : Context) (runtime : Runtime) (name : String)
    (slot : Nat) (id : Id) (slotFits : slot < 2^256) (layout : StorageLayout)
    (index : Nat) (field : Field) (offset bytes : Nat)
    (metadata : context.storageField? name =
      some { name, slot, layout? := some (.mapping .uint256 layout) })
    (positive : 0 < field.width) (width : field.width ≤ 256)
    (off : offset * 8 = field.offset) (len : bytes * 8 = field.width)
    (select : ∀ base, State.resolveStoragePathSlot runtime.state base layout [.word index] =
      .ok (Shared.norm (Shared.norm base + field.slot), .packedScalar offset bytes false .uint256)) :
    runtime.loadStoragePath context name [.word id.toNat, .word index] =
      .ok (.word (readField field (stateMemory runtime.state
        (mappingBase (id.zeroExtend 256) (BitVec.ofNat 256 slot) + BitVec.ofNat 256 field.slot))).toNat) := by
  have anchor : runtime.storageBaseAnchor context (.field name) [.word id.toNat, .word index] =
      .ok (slot, .mapping .uint256 layout) := by
    simp only [Runtime.storageBaseAnchor]
    rw [metadata]
    rfl
  unfold Runtime.loadStoragePath Runtime.loadStorageBasePath Runtime.resolveStorageBasePath
  rw [anchor]
  exact load_member runtime.state slot id slotFits layout index field offset bytes
    positive width off len select

private theorem resolve_struct_member (state : State) (base : Nat)
    (layouts : List StorageLayout) (index offset : Nat) (member : StorageLayout)
    (position : StorageLayouts.fieldOffsetAndLayout? (Shared.norm (Shared.norm index)) 0 layouts =
      some (offset, member)) :
    state.resolveStoragePathSlot base (.struct layouts) [.word index] =
      .ok (Shared.norm (Shared.norm base + offset), member) := by
  rw [State.resolveStoragePathSlot]
  change (match structFieldStorageSlot? base layouts (Shared.norm (Shared.norm index)) with
    | some (addr, member) => state.resolveStoragePathSlot addr member []
    | none => Except.error RevertData.indexOutOfBounds) = _
  unfold structFieldStorageSlot?
  rw [position]
  simp only [State.resolveStoragePathSlot]
  rfl

theorem load_left (context : Context) (runtime : Runtime) (id : Id)
    (metadata : context.storageField? "nodes" = some nodesMetadata) :
    runtime.loadStoragePath context "nodes" [.word id.toNat, .word 0] =
      .ok (.word (leftId mappingBase (stateMemory runtime.state) id).toNat) := by
  exact load_mapping_member context runtime "nodes" 17 id (by decide) nodeLayout 0 nodeLeft 0 12
    metadata (by decide) (by decide) rfl rfl (fun base => resolve_struct_member runtime.state base _ 0 0 _ (by simp [Shared.norm, Shared.wordModulus, EvmYul.UInt256.size,
      StorageLayouts.fieldOffsetAndLayout?, StorageLayouts.fieldOffsetAndLayoutFrom?,
      StorageLayout.cursorStep, wordBytes]))

theorem load_right (context : Context) (runtime : Runtime) (id : Id)
    (metadata : context.storageField? "nodes" = some nodesMetadata) :
    runtime.loadStoragePath context "nodes" [.word id.toNat, .word 1] =
      .ok (.word (rightId mappingBase (stateMemory runtime.state) id).toNat) := by
  exact load_mapping_member context runtime "nodes" 17 id (by decide) nodeLayout 1 nodeRight 12 12
    metadata (by decide) (by decide) rfl rfl (fun base => resolve_struct_member runtime.state base _ 1 0 _ (by simp [Shared.norm, Shared.wordModulus, EvmYul.UInt256.size,
      StorageLayouts.fieldOffsetAndLayout?, StorageLayouts.fieldOffsetAndLayoutFrom?,
      StorageLayout.cursorStep, wordBytes]))

theorem load_subtree_lots (context : Context) (runtime : Runtime) (id : Id)
    (metadata : context.storageField? "nodes" = some nodesMetadata) :
    runtime.loadStoragePath context "nodes" [.word id.toNat, .word 3] =
      .ok (.word (rawLots mappingBase (stateMemory runtime.state) id)) := by
  exact load_mapping_member context runtime "nodes" 17 id (by decide) nodeLayout 3 nodeSubtreeLots 0 16
    metadata (by decide) (by decide) rfl rfl (fun base => resolve_struct_member runtime.state base _ 3 1 _ (by simp [Shared.norm, Shared.wordModulus, EvmYul.UInt256.size,
      StorageLayouts.fieldOffsetAndLayout?, StorageLayouts.fieldOffsetAndLayoutFrom?,
      StorageLayout.cursorStep, wordBytes]))

theorem load_bid_lots (context : Context) (runtime : Runtime) (id : Id)
    (metadata : context.storageField? "bids" = some bidsMetadata) :
    runtime.loadStoragePath context "bids" [.word id.toNat, .word 3] =
      .ok (.word (bidWeight mappingBase (stateMemory runtime.state) id)) := by
  exact load_mapping_member context runtime "bids" 15 id (by decide) bidLayout 3 bidLots 0 32
    metadata (by decide) (by decide) rfl rfl (fun base => resolve_struct_member runtime.state base _ 3 1 _ (by simp [Shared.norm, Shared.wordModulus, EvmYul.UInt256.size,
      StorageLayouts.fieldOffsetAndLayout?, StorageLayouts.fieldOffsetAndLayoutFrom?,
      StorageLayout.cursorStep, wordBytes]))

theorem load_bid_minimum (context : Context) (runtime : Runtime) (id : Id)
    (metadata : context.storageField? "bids" = some bidsMetadata) :
    runtime.loadStoragePath context "bids" [.word id.toNat, .word 4] =
      .ok (.word (price mappingBase (stateMemory runtime.state) id)) := by
  exact load_mapping_member context runtime "bids" 15 id (by decide) bidLayout 4 bidMinimumField 0 32
    metadata (by decide) (by decide) rfl rfl (fun base => resolve_struct_member runtime.state base _ 4 2 _ (by simp [Shared.norm, Shared.wordModulus, EvmYul.UInt256.size,
      StorageLayouts.fieldOffsetAndLayout?, StorageLayouts.fieldOffsetAndLayoutFrom?,
      StorageLayout.cursorStep, wordBytes]))

end Inv54.PrefixExecution

#print axioms Inv54.PrefixExecution.load_root
#print axioms Inv54.PrefixExecution.load_left
#print axioms Inv54.PrefixExecution.load_right
#print axioms Inv54.PrefixExecution.load_subtree_lots
#print axioms Inv54.PrefixExecution.load_bid_lots
#print axioms Inv54.PrefixExecution.load_bid_minimum
