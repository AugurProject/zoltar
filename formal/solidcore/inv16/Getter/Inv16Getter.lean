import Inv16QuestionMapNonzero
import SolidCore.Solidity.Keccak
import Inv16GetterLayout

set_option warningAsError true

namespace Inv16FreshRoot.Getter

abbrev Word := BitVec 256
abbrev Root := BitVec 64
abbrev Storage := Word → Word

-- Solidity mapping preimage is the padded key followed by the mapping slot.
def wordBytes (word : Word) : List Nat :=
  (List.range 32).map fun i => (word.toNat >>> (8 * (31 - i))) % 256

def mappingSlot (key slot : Word) : Word :=
  BitVec.ofNat 256 <| SolidCore.Solidity.Source.Keccak.wordFromBytesBE <|
    SolidCore.Solidity.Source.Keccak.keccak256Bytes (wordBytes key ++ wordBytes slot)

def field (width : Nat) (packed : Word) (byteOffset : Nat) : BitVec width :=
  BitVec.ofNat width (packed.toNat >>> (8 * byteOffset))

structure Row where
  key : Word
  value : Word
  left : Root
  right : Root
  bit : BitVec 16

def readRow (storage : Storage) (base : Word) (root : Root) : Row :=
  let slot := mappingSlot (root.zeroExtend 256) (base + Layout.nodes)
  let links := storage (slot + Layout.links)
  ⟨storage (slot + Layout.key), storage (slot + Layout.value),
    field 64 links Layout.leftByte, field 64 links Layout.rightByte,
    field 16 links Layout.bitByte⟩

def readIndex (storage : Storage) (base question : Word) : Root :=
  field 64 (storage (mappingSlot question (base + Layout.indices))) 0

def Row.toModel (row : Row) : StorageNode :=
  ⟨row.key.toNat, row.value.toNat, row.left.toNat, row.right.toNat, row.bit.toNat⟩

def decodeTree (storage : Storage) (base : Word) : DecodedStore :=
  ⟨(field 64 (storage (base + Layout.lastId)) Layout.lastIdByte).toNat,
    fun id => (readRow storage base (BitVec.ofNat 64 id)).toModel⟩

-- The read proof needs only the allocated, decoded view of the raw storage.
def TreeStorageRep (tree : DecodedStore) (storage : Storage) (base : Word) : Prop :=
  allocatedPrefix tree = allocatedPrefix (decodeTree storage base)

def mask (bit : BitVec 16) : Word :=
  (1 : Word) <<< (bit - 1).toNat

theorem maskZero_iff (key : Word) {bit : BitVec 16} (live : bit ≠ 0) :
    key &&& mask bit = 0 ↔ key.toNat.testBit (bit.toNat - 1) = false := by
  have positive : 0 < bit.toNat := by
    exact Nat.pos_of_ne_zero (fun h => live (BitVec.eq_of_toNat_eq (by simpa using h)))
  have shift : (bit - 1).toNat = bit.toNat - 1 :=
    BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simp; omega)
  have maskEq : mask bit = BitVec.twoPow 256 (bit.toNat - 1) := by
    unfold mask
    rw [shift]
    rfl
  rw [maskEq, BitVec.eq_of_getLsbD_eq_iff]
  constructor
  · intro h
    by_cases inWord : bit.toNat - 1 < 256
    · have atBit := h _ inWord
      change _ = (0#256).getLsbD _ at atBit
      simpa only [BitVec.getLsbD_and, BitVec.getLsbD_twoPow, inWord, decide_true,
        Bool.and_true, BitVec.getLsbD_zero, BitVec.testBit_toNat] using atBit
    · exact Nat.testBit_lt_two_pow
        (Nat.lt_of_lt_of_le key.isLt (Nat.pow_le_pow_right (by decide) (by omega)))
  · intro h i _
    by_cases atBit : bit.toNat - 1 = i
    · subst i
      simp [← BitVec.testBit_toNat, h]
    · simp [atBit]

def nextRoot (row : Row) (key : Word) : Root :=
  if key &&& mask row.bit = 0 then row.left else row.right

theorem nextRoot_toNat (row : Row) (key : Word) (live : row.bit ≠ 0) :
    (nextRoot row key).toNat =
      if key.toNat.testBit (row.bit.toNat - 1) then row.right.toNat else row.left.toNat := by
  simp only [nextRoot, maskZero_iff key live]
  cases key.toNat.testBit (row.bit.toNat - 1) <;> rfl

-- Source-level while semantics. Fuel counts visits to nonzero roots only.
-- The named return is initialized to zero, including at a zero-fuel exit.
def runTree (storage : Storage) (base key : Word) : Nat → Root → Option Word
  | 0, root => if root = 0 then some 0 else none
  | fuel + 1, root =>
      if root = 0 then some 0 else
        let row := readRow storage base root
        if row.bit = 0 then some (if row.key = key then row.value else 0)
        else runTree storage base key fuel (nextRoot row key)

def runQuestion (storage : Storage) (base question : Word) (fuel : Nat)
    (root : Root) : Option Word :=
  let index := readIndex storage base question
  if index = 0 then some 0
  else runTree storage (base + Layout.tree) (index.zeroExtend 256) fuel root

private theorem readAllocated {tree : DecodedStore} {storage : Storage} {base : Word}
    (decoded : TreeStorageRep tree storage base) {root : Root} {node : Node}
    (read : allocatedPrefix tree root.toNat = some node) :
    (readRow storage base root).toModel.decode = node := by
  rw [show allocatedPrefix tree = _ from decoded] at read
  unfold allocatedPrefix at read
  split at read
  · simpa [decodeTree] using read
  · contradiction

private theorem leafRead {row : Row} {k v : Nat}
    (decoded : row.toModel.decode = .leaf k v) :
    row.bit = 0 ∧ row.key.toNat = k ∧ row.value.toNat = v := by
  unfold Row.toModel StorageNode.decode at decoded
  split at decoded
  · rename_i h
    have zero : row.bit = 0 := BitVec.eq_of_toNat_eq (by simpa using h)
    cases decoded
    exact ⟨zero, rfl, rfl⟩
  · contradiction

private theorem branchRead {row : Row} {k b l r : Nat}
    (decoded : row.toModel.decode = .branch k b l r) :
    row.bit ≠ 0 ∧ row.bit.toNat = b ∧ row.left.toNat = l ∧ row.right.toNat = r := by
  unfold Row.toModel StorageNode.decode at decoded
  split at decoded
  · contradiction
  · rename_i h
    cases decoded
    exact ⟨fun zero => h (by simp [zero]), rfl, rfl, rfl⟩

theorem treeAgreement {storage : Storage} {base key : Word} {tree : DecodedStore}
    (decoded : TreeStorageRep tree storage base) {root : Root} {shape : Tree}
    (represented : Represents (allocatedPrefix tree) root.toNat shape)
    {fuel : Nat} (enough : shape.height ≤ fuel) :
    ∃ word, runTree storage base key fuel root = some word ∧
      lookup (allocatedPrefix tree) key.toNat fuel root.toNat = some word.toNat := by
  induction fuel generalizing root shape with
  | zero =>
    generalize eq : root.toNat = id at represented
    cases represented with
    | empty =>
      have zero : root = 0 := BitVec.eq_of_toNat_eq eq
      subst root
      exact ⟨0, rfl, rfl⟩
    | leaf => simp [Tree.height] at enough
    | branch => simp [Tree.height] at enough
  | succ fuel ih =>
    generalize eq : root.toNat = id at represented
    cases represented with
    | empty =>
      have zero : root = 0 := BitVec.eq_of_toNat_eq eq
      subst root
      exact ⟨0, rfl, rfl⟩
    | leaf live read =>
      subst id
      have nz : root ≠ 0 := fun h => live (by simp [h])
      obtain ⟨bit, k, v⟩ := leafRead (readAllocated decoded read)
      refine ⟨if (readRow storage base root).key = key then
        (readRow storage base root).value else 0, ?_, ?_⟩
      · simp only [runTree, ite_eq_right nz, ite_eq_left bit]
      · simp only [lookup, ite_eq_right live, read, ← k, ← v, BitVec.toNat_eq]
        split <;> rfl
    | @branch id firstKey bit leftId rightId l r live _ read leftRep rightRep =>
      subst id
      have nz : root ≠ 0 := fun h => live (by simp [h])
      obtain ⟨branch, b, left, right⟩ := branchRead (readAllocated decoded read)
      have direction := nextRoot_toNat (readRow storage base root) key branch
      rw [b, left, right] at direction
      have child : ∃ t, Represents (allocatedPrefix tree)
          (nextRoot (readRow storage base root) key).toNat t ∧ t.height ≤ fuel := by
        simp only [Tree.height, Nat.succ_le_succ_iff] at enough
        rw [direction]
        split
        · exact ⟨r, rightRep, Nat.le_trans (Nat.le_max_right ..) enough⟩
        · exact ⟨l, leftRep, Nat.le_trans (Nat.le_max_left ..) enough⟩
      obtain ⟨t, rep, bound⟩ := child
      obtain ⟨word, execution, result⟩ := ih rep bound
      exact ⟨word, by simpa only [runTree, ite_eq_right nz, ite_eq_right branch] using execution,
        by simpa only [lookup, ite_eq_right live, read, ← direction] using result⟩

theorem questionUnassigned {storage : Storage} {base question : Word}
    (missing : readIndex storage base question = 0) (fuel : Nat) (root : Root) :
    runQuestion storage base question fuel root = some 0 := by
  simp [runQuestion, missing]

theorem questionZeroRoot (storage : Storage) (base question : Word) (fuel : Nat) :
    runQuestion storage base question fuel 0 = some 0 := by
  cases fuel <;> simp [runQuestion, runTree]

theorem questionAgreement {storage : Storage} {base question : Word}
    {state : QuestionMap.State}
    (tree : TreeStorageRep state.tree storage (base + Layout.tree))
    (index : state.indices.index question.toNat = (readIndex storage base question).toNat)
    {root : Root} {shape : Tree}
    (represented : Represents (allocatedPrefix state.tree) root.toNat shape)
    {fuel : Nat} (enough : shape.height ≤ fuel) :
    ∃ word, runQuestion storage base question fuel root = some word ∧
      QuestionMap.questionValue state root.toNat fuel question.toNat = some word.toNat := by
  by_cases missing : readIndex storage base question = 0
  · exact ⟨0, questionUnassigned missing fuel root,
      by simp [QuestionMap.questionValue, index, missing]⟩
  · have assigned : (readIndex storage base question).toNat ≠ 0 :=
      fun h => missing (BitVec.eq_of_toNat_eq (by simpa using h))
    obtain ⟨word, run, result⟩ :=
      treeAgreement (key := (readIndex storage base question).zeroExtend 256)
        tree represented enough
    have width := (readIndex storage base question).isLt
    have widened : ((readIndex storage base question).zeroExtend 256).toNat =
        (readIndex storage base question).toNat := by
      simp [Nat.mod_eq_of_lt (show (readIndex storage base question).toNat < 2 ^ 256 by omega)]
    exact ⟨word, by simpa only [runQuestion, ite_eq_right missing] using run,
      by simpa [QuestionMap.questionValue, index, assigned, widened] using result⟩

#print axioms maskZero_iff
#print axioms treeAgreement
#print axioms questionAgreement

end Inv16FreshRoot.Getter
