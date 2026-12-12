import Inv51Layout

namespace Inv51.Storage
set_option maxRecDepth 4096
abbrev Word := BitVec 256
abbrev Id := BitVec 96
abbrev Memory := Word → Word

/-- Supply the Solidity mapping base hash of the padded key and mapping slot. -/
abbrev MappingBase := Word → Word → Word

def nodeCell (base : MappingBase) (id : Id) (slot : Nat) : Word :=
  base (id.zeroExtend 256) (BitVec.ofNat 256 nodesSlot) + BitVec.ofNat 256 slot

def bidCell (base : MappingBase) (id : Id) (slot : Nat) : Word :=
  base (id.zeroExtend 256) (BitVec.ofNat 256 bidsSlot) + BitVec.ofNat 256 slot

/-- Separation is required on the resulting word addresses, including slot
    addition modulo 2^256. Distinct Solidity keys alone do not prove this. -/
structure Separated (base : MappingBase) : Prop where
  nodes : ∀ (i j : Id) (s t : Nat), s < 3 → t < 3 →
    (i ≠ j ∨ s ≠ t) → nodeCell base i s ≠ nodeCell base j t
  nodeBid : ∀ (i j : Id) (s t : Nat), s < 3 → t < 3 →
    nodeCell base i s ≠ bidCell base j t

def readField (field : Field) (word : Word) : BitVec field.width :=
  word.extractLsb' field.offset field.width

def fieldMask (field : Field) : Word :=
  ((~~~(0 : BitVec field.width)).zeroExtend 256) <<< field.offset

def replaceField (field : Field) (word : Word) (value : BitVec field.width) : Word :=
  (word &&& ~~~fieldMask field) ||| (value.zeroExtend 256 <<< field.offset)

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

structure Links where
  left : Id
  right : Id
  height : BitVec 8

def decodeLinks (word : Word) : Links :=
  ⟨readField nodeLeft word, readField nodeRight word, readField nodeHeight word⟩

structure Lots where
  subtreeLots : BitVec 128
  removedLots : BitVec 128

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
macro "packed_bits" : tactic =>
  `(tactic| (
    apply BitVec.eq_of_getLsbD_eq
    intro bit inBounds
    simp only [readField, BitVec.getLsbD_extractLsb']
    -- Lean 4.36: unfold the field first so `value : BitVec field.width` is reducibly well-typed for `rw`.
    dsimp [nodeLeft, nodeRight, nodeHeight, nodeSubtreeLots, nodeRemovedLots] at *
    rw [replace_bit _ _ _ _ (by omega)]
    dsimp [nodeLeft, nodeRight, nodeHeight, nodeSubtreeLots, nodeRemovedLots] at *
    first
    | rw [ite_eq_left (by omega)]
      simp only [inBounds, decide_true, Bool.true_and]
      congr 1 <;> omega
    | rw [ite_eq_right (by omega)]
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
