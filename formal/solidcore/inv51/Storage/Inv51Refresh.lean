import Inv51Packed

namespace Inv51.Storage

/-- Packed store of a member of node `id`. -/
def writeNode (base : MappingBase) (memory : Memory) (id : Id) (field : Field)
    (value : BitVec field.width) : Memory :=
  writeField memory (nodeCell base id field.slot) field value

@[simp] theorem writeNode_same (base : MappingBase) (memory : Memory) (id : Id)
    (field : Field) (value : BitVec field.width) :
    writeNode base memory id field value (nodeCell base id field.slot) =
      replaceField field (memory (nodeCell base id field.slot)) value := writeField_here ..

theorem writeNode_other (base : MappingBase) (apart : Separated base) (memory : Memory)
    (id other : Id) (field : Field) (value : BitVec field.width) (slot : Nat)
    (source : field.slot < 3) (target : slot < 3) (distinct : other ≠ id ∨ slot ≠ field.slot) :
    writeNode base memory id field value (nodeCell base other slot) =
      memory (nodeCell base other slot) :=
  writeField_elsewhere _ _ _ _ _ (apart.nodes other id slot field.slot target source distinct)

theorem writeNode_bid (base : MappingBase) (apart : Separated base) (memory : Memory)
    (id other : Id) (field : Field) (value : BitVec field.width) (slot : Nat)
    (source : field.slot < 3) (target : slot < 3) :
    writeNode base memory id field value (bidCell base other slot) =
      memory (bidCell base other slot) :=
  writeField_elsewhere _ _ _ _ _ (apart.nodeBid id other field.slot slot source target).symm

/-- The three decoded words of a node. -/
structure Node where
  /-- First word: child links and cached height. -/
  links : Links
  /-- Second word: subtree and removed lots. -/
  lots : Lots
  /-- Third word with the fee amounts, left undecoded. -/
  fees : Word

/-- Replaces the cached height and subtree lots and keeps every other member. -/
def Node.cache (node : Node) (height lots : Nat) : Node :=
  { node with
    links := { node.links with height := BitVec.ofNat 8 height }
    lots := { node.lots with subtreeLots := BitVec.ofNat 128 lots } }

/-- Decodes the three words of node `id`. -/
def decodeNode (base : MappingBase) (memory : Memory) (id : Id) : Node :=
  ⟨decodeLinks (memory (nodeCell base id 0)),
   decodeLots (memory (nodeCell base id 1)), memory (nodeCell base id 2)⟩

theorem decodeNode_other (base : MappingBase) (apart : Separated base) (memory : Memory)
    (id other : Id) (field : Field) (value : BitVec field.width)
    (source : field.slot < 3) (distinct : other ≠ id) :
    decodeNode base (writeNode base memory id field value) other = decodeNode base memory other := by
  unfold decodeNode
  rw [writeNode_other base apart _ _ _ _ _ 0 source (by decide) (.inl distinct),
      writeNode_other base apart _ _ _ _ _ 1 source (by decide) (.inl distinct),
      writeNode_other base apart _ _ _ _ _ 2 source (by decide) (.inl distinct)]

@[simp] theorem write_left_decoded (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id value : Id) :
    decodeNode base (writeNode base memory id nodeLeft value) id =
      { decodeNode base memory id with links := { (decodeNode base memory id).links with left := value } } := by
  unfold decodeNode
  rw [show (0 : Nat) = nodeLeft.slot from rfl, writeNode_same, decode_replace_left,
      writeNode_other base apart _ _ _ _ _ 1 (by decide) (by decide) (.inr (by decide)),
      writeNode_other base apart _ _ _ _ _ 2 (by decide) (by decide) (.inr (by decide))]

@[simp] theorem write_right_decoded (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id value : Id) :
    decodeNode base (writeNode base memory id nodeRight value) id =
      { decodeNode base memory id with links := { (decodeNode base memory id).links with right := value } } := by
  unfold decodeNode
  rw [show (0 : Nat) = nodeRight.slot from rfl, writeNode_same, decode_replace_right,
      writeNode_other base apart _ _ _ _ _ 1 (by decide) (by decide) (.inr (by decide)),
      writeNode_other base apart _ _ _ _ _ 2 (by decide) (by decide) (.inr (by decide))]

@[simp] theorem write_height_decoded (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id : Id) (value : BitVec 8) :
    decodeNode base (writeNode base memory id nodeHeight value) id =
      { decodeNode base memory id with links := { (decodeNode base memory id).links with height := value } } := by
  unfold decodeNode
  rw [show (0 : Nat) = nodeHeight.slot from rfl, writeNode_same, decode_replace_height,
      writeNode_other base apart _ _ _ _ _ 1 (by decide) (by decide) (.inr (by decide)),
      writeNode_other base apart _ _ _ _ _ 2 (by decide) (by decide) (.inr (by decide))]

@[simp] theorem write_lots_decoded (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id : Id) (value : BitVec 128) :
    decodeNode base (writeNode base memory id nodeSubtreeLots value) id =
      { decodeNode base memory id with lots := { (decodeNode base memory id).lots with subtreeLots := value } } := by
  unfold decodeNode
  rw [show (1 : Nat) = nodeSubtreeLots.slot from rfl, writeNode_same, decode_replace_lots,
      writeNode_other base apart _ _ _ _ _ 0 (by decide) (by decide) (.inr (by decide)),
      writeNode_other base apart _ _ _ _ _ 2 (by decide) (by decide) (.inr (by decide))]

/-- Lots of bid `id` read from storage. -/
def bidWeight (base : MappingBase) (memory : Memory) (id : Id) : Nat :=
  (readField bidLots (memory (bidCell base id bidLots.slot))).toNat

/-- Height that `_refresh` stores for `id`: one more than the taller cached child height. -/
def refreshHeight (base : MappingBase) (memory : Memory) (id : Id) : Nat :=
  let links := (decodeNode base memory id).links
  max (decodeNode base memory links.left).links.height.toNat
    (decodeNode base memory links.right).links.height.toNat + 1

/-- Subtree lots that `_refresh` stores for `id`: both child caches plus the lots of the bid
    itself. -/
def refreshLots (base : MappingBase) (memory : Memory) (id : Id) : Nat :=
  let links := (decodeNode base memory id).links
  (decodeNode base memory links.left).lots.subtreeLots.toNat + bidWeight base memory id +
    (decodeNode base memory links.right).lots.subtreeLots.toNat

/-- Successful branch of the ordered Solidity writes. The final uint128
    bound also bounds both uint256 additions, since all summands are natural. -/
def refresh (base : MappingBase) (memory : Memory) (id : Id) : Option Memory := do
  let height := refreshHeight base memory id
  if height ≥ 2^8 then none else
    let withHeight := writeNode base memory id nodeHeight (BitVec.ofNat 8 height)
    let lots := refreshLots base withHeight id
    if lots ≥ 2^128 then none else
      some (writeNode base withHeight id nodeSubtreeLots (BitVec.ofNat 128 lots))

theorem refreshLots_after_height (base : MappingBase) (apart : Separated base)
    (memory : Memory) (id : Id) (height : BitVec 8) :
    refreshLots base (writeNode base memory id nodeHeight height) id = refreshLots base memory id := by
  have lots (other : Id) :
      (decodeNode base (writeNode base memory id nodeHeight height) other).lots =
        (decodeNode base memory other).lots := by
    by_cases same : other = id
    · subst other
      rw [write_height_decoded base apart]
    · rw [decodeNode_other base apart _ _ _ _ _ (by decide) same]
  unfold refreshLots bidWeight
  rw [write_height_decoded base apart, writeNode_bid base apart _ _ _ _ _ _ (by decide) (by decide)]
  dsimp only
  rw [lots, lots]

theorem refresh_success (base : MappingBase) (apart : Separated base)
    (memory result : Memory) (id : Id) (success : refresh base memory id = some result) :
    let height := refreshHeight base memory id
    let lots := refreshLots base memory id
    (decodeNode base result id).links.height.toNat = height ∧
    (decodeNode base result id).lots.subtreeLots.toNat = lots ∧
    decodeNode base result id = (decodeNode base memory id).cache height lots ∧
    (∀ other, other ≠ id → decodeNode base result other = decodeNode base memory other) ∧
    (∀ other slot, slot < 3 → result (bidCell base other slot) = memory (bidCell base other slot)) := by
  simp only [refresh, refreshLots_after_height base apart] at success
  split at success
  · contradiction
  · rename_i height
    split at success
    · contradiction
    · rename_i lots
      injection success with same
      subst result
      dsimp only
      refine ⟨?_, ?_, ?_, ?_, ?_⟩
      · rw [write_lots_decoded base apart, write_height_decoded base apart]
        exact Nat.mod_eq_of_lt (by omega)
      · rw [write_lots_decoded base apart]
        exact Nat.mod_eq_of_lt (by omega)
      · rw [write_lots_decoded base apart, write_height_decoded base apart]
        rfl
      · intro other distinct
        rw [decodeNode_other base apart _ _ _ _ _ (by decide) distinct,
            decodeNode_other base apart _ _ _ _ _ (by decide) distinct]
      · intro other slot valid
        rw [writeNode_bid base apart _ _ _ _ _ _ (by decide) valid,
            writeNode_bid base apart _ _ _ _ _ _ (by decide) valid]

end Inv51.Storage
