import Inv51Layout

namespace Inv51.Storage
set_option maxRecDepth 4096
/-- A 256-bit EVM storage word. -/
abbrev Word := BitVec 256
/-- A uint96 bid and node ID. -/
abbrev Id := BitVec 96
/-- Contract storage as a map from slot address to word. -/
abbrev Memory := Word → Word

/-- Supply the Solidity mapping base hash of the padded key and mapping slot. -/
abbrev MappingBase := Word → Word → Word

/-- Address of word `slot` of the `nodes` entry for `id`. -/
def nodeCell (base : MappingBase) (id : Id) (slot : Nat) : Word :=
  base (id.zeroExtend 256) (BitVec.ofNat 256 nodesSlot) + BitVec.ofNat 256 slot

/-- Address of word `slot` of the `bids` entry for `id`. -/
def bidCell (base : MappingBase) (id : Id) (slot : Nat) : Word :=
  base (id.zeroExtend 256) (BitVec.ofNat 256 bidsSlot) + BitVec.ofNat 256 slot

/-- Separation is required on the resulting word addresses, including slot
    addition modulo 2^256. Distinct Solidity keys alone do not prove this. -/
structure Separated (base : MappingBase) : Prop where
  /-- Distinct node words have distinct addresses. -/
  nodes : ∀ (i j : Id) (s t : Nat), s < 3 → t < 3 →
    (i ≠ j ∨ s ≠ t) → nodeCell base i s ≠ nodeCell base j t
  /-- No node word aliases a bid word. -/
  nodeBid : ∀ (i j : Id) (s t : Nat), s < 3 → t < 3 →
    nodeCell base i s ≠ bidCell base j t

/-- Extracts a packed member from a word. -/
def readField (field : Field) (word : Word) : BitVec field.width :=
  word.extractLsb' field.offset field.width

/-- Mask of the bits a member occupies within its word. -/
def fieldMask (field : Field) : Word :=
  ((~~~(0 : BitVec field.width)).zeroExtend 256) <<< field.offset

/-- Overwrites the bits of a member and keeps the rest of the word, as a packed Solidity store
    does. -/
def replaceField (field : Field) (word : Word) (value : BitVec field.width) : Word :=
  (word &&& ~~~fieldMask field) ||| (value.zeroExtend 256 <<< field.offset)

/-- Packed store of a member into `cell`. Every other cell is unchanged. -/
def writeField (memory : Memory) (cell : Word) (field : Field)
    (value : BitVec field.width) : Memory :=
  fun address => if address = cell then replaceField field (memory cell) value else memory address

@[simp] theorem writeField_here (memory : Memory) (cell : Word) (field : Field)
    (value : BitVec field.width) :
    writeField memory cell field value cell = replaceField field (memory cell) value := by
  simp [writeField]

theorem writeField_elsewhere (memory : Memory) (cell address : Word) (field : Field)
    (value : BitVec field.width) (apart : address ≠ cell) :
    writeField memory cell field value address = memory address := by
  simp [writeField, apart]

/-- Decoded tree members of the first node word. -/
structure Links where
  /-- Left child ID. -/
  left : Id
  /-- Right child ID. -/
  right : Id
  /-- Cached height. -/
  height : BitVec 8

/-- Decodes the links and height of the first node word. -/
def decodeLinks (word : Word) : Links :=
  ⟨readField nodeLeft word, readField nodeRight word, readField nodeHeight word⟩

/-- Decoded members of the second node word. -/
structure Lots where
  /-- Cached subtree lots. -/
  subtreeLots : BitVec 128
  /-- Removed-lot counter, outside the tree projection. -/
  removedLots : BitVec 128

/-- Decodes the second node word. -/
def decodeLots (word : Word) : Lots :=
  ⟨readField nodeSubtreeLots word, readField nodeRemovedLots word⟩

theorem replace_bit (field : Field) (word : Word) (value : BitVec field.width)
    (bit : Nat) (bound : bit < 256) :
    (replaceField field word value).getLsbD bit =
      if field.offset ≤ bit ∧ bit < field.offset + field.width
      then value.getLsbD (bit - field.offset) else word.getLsbD bit := by
  unfold replaceField fieldMask
  simp only [BitVec.getLsbD_and, BitVec.getLsbD_or, BitVec.getLsbD_not,
    BitVec.getLsbD_shiftLeft, BitVec.zeroExtend_eq_setWidth, BitVec.getLsbD_setWidth]
  have subBound : bit - field.offset < 256 := by omega
  by_cases shifted : bit < field.offset
  · have outside : ¬ (field.offset ≤ bit ∧ bit < field.offset + field.width) := by omega
    simp [shifted, bound, outside]
  · have start : field.offset ≤ bit := by omega
    by_cases inside : bit - field.offset < field.width
    · have stop : bit < field.offset + field.width := by omega
      simp [shifted, inside, start, stop, bound, subBound]
    · have stop : ¬ bit < field.offset + field.width := by omega
      have zero := BitVec.getLsbD_of_ge value (bit - field.offset) (by omega)
      simp [shifted, inside, stop, bound, subBound, zero]

open Lean.Parser.Tactic in
/-- Proves that decoding a member after a packed store reads either the stored value or the
    unchanged member, by comparing the two words bit by bit. -/
macro "packed_bits" : tactic =>
  `(tactic| (
    apply BitVec.eq_of_getLsbD_eq
    intro bit inBounds
    simp only [readField, BitVec.getLsbD_extractLsb']
    rw [replace_bit _ _ _ _ (by dsimp [nodeLeft, nodeRight, nodeHeight,
      nodeSubtreeLots, nodeRemovedLots] at *; omega)]
    dsimp [nodeLeft, nodeRight, nodeHeight, nodeSubtreeLots, nodeRemovedLots] at *
    first
    | rw [if_pos (by omega)]
      simp only [inBounds, decide_true, Bool.true_and]
      congr 1 <;> omega
    | rw [if_neg (by omega)]
  ))

@[simp] theorem decode_replace_left (word : Word) (value : Id) :
    decodeLinks (replaceField nodeLeft word value) = { decodeLinks word with left := value } := by
  unfold decodeLinks
  congr 1 <;> packed_bits

@[simp] theorem decode_replace_right (word : Word) (value : Id) :
    decodeLinks (replaceField nodeRight word value) = { decodeLinks word with right := value } := by
  unfold decodeLinks
  congr 1 <;> packed_bits

@[simp] theorem decode_replace_height (word : Word) (value : BitVec 8) :
    decodeLinks (replaceField nodeHeight word value) = { decodeLinks word with height := value } := by
  unfold decodeLinks
  congr 1 <;> packed_bits

@[simp] theorem decode_replace_lots (word : Word) (value : BitVec 128) :
    decodeLots (replaceField nodeSubtreeLots word value) =
      { decodeLots word with subtreeLots := value } := by
  unfold decodeLots
  congr 1 <;> packed_bits

/-- The mask also frames padding and any bits not used by decoded fields. -/
theorem replace_preserves_outside_mask (field : Field) (word : Word)
    (value : BitVec field.width) :
    replaceField field word value &&& ~~~fieldMask field = word &&& ~~~fieldMask field := by
  unfold replaceField fieldMask
  apply BitVec.eq_of_getLsbD_eq
  intro bit inBounds
  simp only [BitVec.getLsbD_and, BitVec.getLsbD_or, BitVec.getLsbD_not,
    BitVec.getLsbD_shiftLeft, BitVec.zeroExtend_eq_setWidth, BitVec.getLsbD_setWidth]
  have subBound : bit - field.offset < 256 := by omega
  by_cases inside : bit - field.offset < field.width
  · by_cases shifted : bit < field.offset <;> simp [inside, shifted, inBounds, subBound]
  · have zero := BitVec.getLsbD_of_ge value (bit - field.offset) (by omega)
    simp [inside, inBounds, zero]

end Inv51.Storage
