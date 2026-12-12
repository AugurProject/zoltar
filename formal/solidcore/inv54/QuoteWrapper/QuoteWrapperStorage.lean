import QuoteRead

set_option maxRecDepth 8192

namespace Inv54.QuoteWrapper

open SolidCore.Solidity SolidCore.Solidity.Source Inv54.QuoteRead Inv51.Storage
open Inv18.PublicHistory

private def bidMembers : List StorageLayout :=
  [.packedScalar 0 20 false .address, .packedScalar 20 1 false .bool,
   .packedScalar 21 1 false .bool, .packedScalar 0 32 false .uint256,
   .packedScalar 0 32 false .uint256]

def bidLayout : StorageLayout := .struct bidMembers

def bidField : StorageField :=
  { name := "bids", slot := 15, layout? := some (.mapping .uint256 bidLayout) }

def bidSlot (key : BitVec 256) : Nat := mappingStorageSlot 15 key.toNat

private theorem keccak_normalized (bytes : List Nat) :
    Shared.norm (keccakWord bytes) = keccakWord bytes := by
  unfold keccakWord bytesToWordBE Shared.norm
  exact Nat.mod_mod _ _

private theorem slot_clean (key : BitVec 256) :
    Shared.norm (bidSlot key) = bidSlot key :=
  keccak_normalized _

theorem model_slot (key : BitVec 256) :
    (mappingBase key (BitVec.ofNat 256 bidsSlot)).toNat = bidSlot key := by
  unfold mappingBase
  rw [BitVec.toNat_ofNat]
  change Shared.norm (bidSlot key) = _
  exact slot_clean key

attribute [local irreducible] bidSlot

theorem bind_bid (context : Context) (runtime : Runtime) (key : BitVec 256)
    (field : context.storageField? "bids" = some bidField) :
    runtime.bindStorageRef context (.field "bids") [.word key.toNat] =
      .ok (.storageSlotRef (bidSlot key) bidLayout) := by
  have clean : Shared.norm key.toNat = key.toNat := Nat.mod_eq_of_lt key.isLt
  have hashed : mappingStorageSlotForKey 15 .uint256 (.word key.toNat) =
      .ok (mappingStorageSlot 15 key.toNat) := by
    change Except.ok (mappingStorageSlot 15 (Shared.norm key.toNat)) = _
    rw [clean]
  unfold Runtime.bindStorageRef Runtime.resolveStorageBasePath Runtime.storageBaseAnchor
  simp only [field]
  change (do
    let (slot, layout) ← State.resolveStoragePathSlot runtime.state 15
      (.mapping .uint256 bidLayout) [.word key.toNat]
    Except.ok (Value.storageSlotRef slot layout)) = _
  rw [State.resolveStoragePathSlot]
  rw [hashed]
  simp only [Bind.bind, Except.bind, State.resolveStoragePathSlot]
  rw [bidSlot]

private theorem storage_address (state : State) (slot : BitVec 256) :
    state.loadStorageLayoutAt slot.toNat (.packedScalar 0 20 false .address) =
      .ok (.word (readField ownerField (stateMemory state slot)).toNat) := by
  have packed := packed_field_exact state slot ownerField (by decide) (by decide)
  change wordBitRange 0 160 (state.loadSlot slot.toNat) = _ at packed
  simp only [State.loadStorageLayoutAt, StorageLayout.depth, State.loadStorageLayoutAtFuel,
    packedStorageValueFromWord?, Ty.storageValueFromWord?]
  change Except.ok (Value.word (Shared.Account.addressWord
    (wordBitRange 0 160 (state.loadSlot slot.toNat)))) = _
  rw [packed]
  congr 2
  unfold Shared.Account.addressWord
  let value := readField ownerField (stateMemory state slot)
  have bounded : value.toNat < 2 ^ 160 := value.isLt
  have clean : Shared.norm value.toNat = value.toNat :=
    Nat.mod_eq_of_lt (Nat.lt_trans bounded (by decide : 2 ^ 160 < 2 ^ 256))
  rw [clean]
  exact Nat.mod_eq_of_lt bounded

private theorem storage_settled (state : State) (slot : BitVec 256) :
    state.loadStorageLayoutAt slot.toNat (.packedScalar 20 1 false .bool) =
      .ok (.word (if readField settledField (stateMemory state slot) = 0 then 0 else 1)) := by
  have packed := packed_field_exact state slot settledField (by decide) (by decide)
  change wordBitRange 160 8 (state.loadSlot slot.toNat) = _ at packed
  let value := readField settledField (stateMemory state slot)
  have clean : Shared.norm value.toNat = value.toNat :=
    Nat.mod_eq_of_lt (Nat.lt_trans value.isLt (by decide : 2 ^ 8 < 2 ^ 256))
  simp only [State.loadStorageLayoutAt, StorageLayout.depth, State.loadStorageLayoutAtFuel,
    packedStorageValueFromWord?, Ty.storageValueFromWord?]
  change Except.ok (Value.word (if Shared.norm (wordBitRange 160 8 (state.loadSlot slot.toNat)) % 256 == 0
    then 0 else 1)) = _
  rw [packed]
  change Except.ok (Value.word (if Shared.norm value.toNat % 256 == 0 then 0 else 1)) = _
  have bounded : value.toNat < 256 := value.isLt
  have zero : value.toNat = 0 ↔ value = 0 := by
    change value.toNat = (0 : BitVec 8).toNat ↔ value = 0
    exact BitVec.toNat_inj
  simp only [clean, Nat.mod_eq_of_lt bounded, beq_iff_eq, zero, value]

private theorem load_member (context : Context) (runtime : Runtime) (slot index offset : Nat)
    (layout : StorageLayout)
    (member : structFieldStorageSlot? slot
        bidMembers (Shared.norm (Shared.norm index)) =
      some (offset, layout)) :
    runtime.loadStorageBasePath context (.slot slot bidLayout) [.word index] =
      runtime.state.loadStorageLayoutAt offset layout := by
  unfold Runtime.loadStorageBasePath Runtime.resolveStorageBasePath Runtime.storageBaseAnchor
  simp only [Bind.bind, Except.bind, bidLayout, State.resolveStoragePathSlot, Value.expectWord]
  rw [member]

local macro "resolve_bid_member" : tactic => `(tactic|
  simp [structFieldStorageSlot?, bidMembers, StorageLayouts.fieldOffsetAndLayout?,
    StorageLayouts.fieldOffsetAndLayoutFrom?, StorageLayout.cursorStep,
    Shared.norm, Shared.wordModulus, normWord, EvmYul.UInt256.size, wordBytes])

theorem read_owner (context : Context) (runtime : Runtime) (slot : BitVec 256) :
    runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 0] =
      .ok (.word (readField ownerField (stateMemory runtime.state slot)).toNat) := by
  rw [load_member context runtime slot.toNat 0 (Shared.norm (Shared.norm slot.toNat + 0))
    (.packedScalar 0 20 false .address) (by resolve_bid_member)]
  have clean : Shared.norm slot.toNat = slot.toNat := Nat.mod_eq_of_lt slot.isLt
  simp only [Nat.add_zero, clean, storage_address]

theorem read_settled (context : Context) (runtime : Runtime) (slot : BitVec 256) :
    runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 1] =
      .ok (.word (if readField settledField (stateMemory runtime.state slot) = 0 then 0 else 1)) := by
  rw [load_member context runtime slot.toNat 1 (Shared.norm (Shared.norm slot.toNat + 0))
    (.packedScalar 20 1 false .bool) (by resolve_bid_member)]
  have clean : Shared.norm slot.toNat = slot.toNat := Nat.mod_eq_of_lt slot.isLt
  simp only [Nat.add_zero, clean, storage_settled]

private theorem read_word_member (context : Context) (runtime : Runtime) (slot : BitVec 256)
    (index offset : Nat)
    (member : structFieldStorageSlot? slot.toNat
        bidMembers (Shared.norm (Shared.norm index)) =
      some (Shared.norm (Shared.norm slot.toNat + offset), .packedScalar 0 32 false .uint256)) :
    runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word index] =
      .ok (.word (stateMemory runtime.state (slot + BitVec.ofNat 256 offset)).toNat) := by
  have clean : Shared.norm slot.toNat = slot.toNat := Nat.mod_eq_of_lt slot.isLt
  rw [load_member _ _ _ _ _ _ member, clean]
  simp only [State.loadStorageLayoutAt, StorageLayout.depth, State.loadStorageLayoutAtFuel,
    packedStorageValueFromWord?, Ty.storageValueFromWord?]
  simp [wordBitRange, stateMemory, BitVec.toNat_add, Shared.norm, Shared.wordModulus,
    EvmYul.UInt256.size, Nat.add_mod_mod]

theorem read_bid_amounts (context : Context) (runtime : Runtime) (slot : BitVec 256) :
    runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 3] =
      .ok (.word (stateMemory runtime.state (slot + 1)).toNat) ∧
    runtime.loadStorageBasePath context (.slot slot.toNat bidLayout) [.word 4] =
      .ok (.word (stateMemory runtime.state (slot + 2)).toNat) :=
  ⟨read_word_member _ _ _ 3 1 (by resolve_bid_member), read_word_member _ _ _ 4 2 (by resolve_bid_member)⟩

def finalizedField : StorageField :=
  { name := "finalized", slot := 9, ty? := some .bool, layout? := some (.scalar .bool),
    packedBytes := 1 }

theorem read_finalized (context : Context) (runtime : Runtime)
    (field : context.storageField? "finalized" = some finalizedField) :
    runtime.loadStorageField context "finalized" =
      .ok (.word (boolWord (Inv18.PublicView.readScalars (stateMemory runtime.state)).finalized)) := by
  let byte := readField ⟨9, 0, 8⟩ (stateMemory runtime.state (9 : BitVec 256))
  have packed := packed_field_exact runtime.state (9 : BitVec 256) ⟨9, 0, 8⟩ (by decide) (by decide)
  change wordBitRange 0 8 (runtime.state.loadSlot 9) = byte.toNat at packed
  unfold Runtime.loadStorageField
  rw [field]
  simp only [finalizedField, StorageField.storageValueFromWord?, Ty.storageValueFromWord?,
    State.loadFieldWord, State.loadFieldSlot, StorageField.isPacked, StorageField.packedBitOffset,
    StorageField.packedBitWidth]
  have result : boolWord (Inv18.PublicView.readScalars (stateMemory runtime.state)).finalized =
      if byte = 0 then 0 else 1 := by
    change (if decide (byte ≠ 0) then 1 else 0) = _
    by_cases empty : byte = 0 <;> simp [empty]
  rw [result]
  change Except.ok (Value.word (if Shared.norm (wordBitRange 0 8 (runtime.state.loadSlot 9)) % 256 == 0
    then 0 else 1)) = Except.ok (Value.word (if byte = 0 then 0 else 1))
  have clean : Shared.norm byte.toNat = byte.toNat :=
    Nat.mod_eq_of_lt (Nat.lt_trans byte.isLt (by decide : 2 ^ 8 < 2 ^ 256))
  have bounded : byte.toNat < 256 := byte.isLt
  have zero : byte.toNat = 0 ↔ byte = 0 := by
    change byte.toNat = (0 : BitVec 8).toNat ↔ byte = 0
    exact BitVec.toNat_inj
  simp only [packed, clean, Nat.mod_eq_of_lt bounded, beq_iff_eq, zero]

def uintField (name : String) (slot : BitVec 256) : StorageField :=
  { name, slot := slot.toNat, ty? := some .uint256, layout? := some (.scalar .uint256) }

theorem read_uint_field (context : Context) (runtime : Runtime) (name : String) (slot : BitVec 256)
    (field : context.storageField? name = some (uintField name slot)) :
    runtime.loadStorageField context name = .ok (.word (runtime.state.loadSlot slot.toNat)) := by
  unfold Runtime.loadStorageField
  rw [field]
  rfl

end Inv54.QuoteWrapper

#print axioms Inv54.QuoteWrapper.bind_bid
#print axioms Inv54.QuoteWrapper.read_owner
#print axioms Inv54.QuoteWrapper.read_settled
#print axioms Inv54.QuoteWrapper.read_bid_amounts
#print axioms Inv54.QuoteWrapper.model_slot
#print axioms Inv54.QuoteWrapper.read_finalized
#print axioms Inv54.QuoteWrapper.read_uint_field
