import Inv41Writers
import Inv16Getter
import FloorLog2

namespace Inv41.FloorRead

open Inv16FreshRoot Inv16FreshRoot.Getter

/-- Source-level execution of the right-link loop in `_last`. -/
def runLast (storage : Storage) (base : Word) : Nat → Root → Option Word
  | 0, _ => none
  | fuel + 1, root =>
    let row := readRow storage base root
    if row.bit = 0 then some row.value else runLast storage base fuel row.right

/-- Fuel bounds node visits along each descent. A sibling fallback starts a
new descent with the remaining depth budget at the caller. -/
def runFloor (storage : Storage) (base key : Word) : Nat → Root → Option Word
  | 0, root => if root = 0 then some 0 else none
  | fuel + 1, root =>
    if root = 0 then some 0 else
      let row := readRow storage base root
      if row.bit = 0 then some (if row.key ≤ key then row.value else 0)
      else
        let different := row.key ^^^ key
        if different ≠ 0 ∧ row.bit.toNat ≤ sourceLog2 different.toNat then
          if row.key > key then some 0 else runLast storage base (fuel + 1) root
        else if key &&& mask row.bit = 0 then runFloor storage base key fuel row.left
        else do
          let value ← runFloor storage base key fuel row.right
          if value = 0 then runLast storage base fuel row.left else some value

def depth : Patricia → Nat
  | .leaf _ => 1
  | .branch _ _ left right => max (depth left) (depth right) + 1

private theorem readAllocated {tree : DecodedStore} {storage : Storage} {base : Word}
    (packed : TreeStorageRep tree storage base) {root : Root} {node : Node}
    (read : allocatedPrefix tree root.toNat = some node) :
    (readRow storage base root).toModel.decode = node := by
  rw [packed] at read
  unfold allocatedPrefix at read
  split at read
  · simpa [decodeTree] using read
  · contradiction

private theorem leafFields {row : Row} {k v : Nat}
    (decoded : row.toModel.decode = .leaf k v) :
    row.bit = 0 ∧ row.key.toNat = k ∧ row.value.toNat = v := by
  unfold Row.toModel StorageNode.decode at decoded
  split at decoded
  · rename_i h
    cases decoded
    exact ⟨BitVec.eq_of_toNat_eq (by simpa using h), rfl, rfl⟩
  · contradiction

private theorem branchFields {row : Row} {k b l r : Nat}
    (decoded : row.toModel.decode = .branch k b l r) :
    row.bit ≠ 0 ∧ row.bit.toNat = b ∧ row.key.toNat = k ∧
      row.left.toNat = l ∧ row.right.toNat = r := by
  unfold Row.toModel StorageNode.decode at decoded
  split at decoded
  · contradiction
  · rename_i h
    cases decoded
    exact ⟨fun zero => h (by simp [zero]), rfl, rfl, rfl, rfl⟩

private theorem wordZero (word : Word) : word = 0 ↔ word.toNat = 0 := by
  constructor
  · rintro rfl
    rfl
  · intro h
    exact BitVec.eq_of_toNat_eq (by simpa using h)

private theorem traversals {tree : DecodedStore} {storage : Storage} {base key : Word}
    (packed : TreeStorageRep tree storage base) {id : Nat} {shape : Patricia}
    (represented : Unfolds (allocatedPrefix tree) id shape)
    (root : Root) (rootId : root.toNat = id) (fuel : Nat) (enough : depth shape ≤ fuel) :
    (runLast storage base fuel root).map BitVec.toNat = some shape.last.value ∧
    (runFloor storage base key fuel root).map BitVec.toNat = some (shape.floorWord key.toNat) := by
  induction represented generalizing root fuel with
  | @leaf id k v nz read =>
    have rootNZ : root ≠ 0 := fun h => nz (by simpa [h] using rootId.symm)
    obtain ⟨bit, stamp, value⟩ := leafFields (readAllocated packed (rootId ▸ read))
    cases fuel with
    | zero => simp [depth] at enough
    | succ fuel =>
      constructor
      · simp only [runLast, ite_eq_left bit, Option.map_some, Patricia.last, value]
      · simp only [runFloor, ite_eq_right rootNZ, ite_eq_left bit, BitVec.le_def, stamp, Patricia.floorWord]
        by_cases eligible : k ≤ key.toNat
        · simp only [ite_eq_left eligible, Option.map_some, value]
        · simp only [ite_eq_right eligible, Option.map_some]
          rfl
  | @branch id rep split l r left right nz read _ _ il ir =>
    have rootNZ : root ≠ 0 := fun h => nz (by simpa [h] using rootId.symm)
    let row := readRow storage base root
    obtain ⟨bitNZ, bit, stamp, leftId, rightId⟩ :=
      branchFields (row := row) (readAllocated packed (rootId ▸ read))
    cases fuel with
    | zero => simp [depth] at enough
    | succ fuel =>
      have sizes : max (depth left) (depth right) ≤ fuel := by
        simpa [depth] using enough
      obtain ⟨lastL, floorL⟩ := il row.left leftId fuel (Nat.le_trans (Nat.le_max_left ..) sizes)
      obtain ⟨lastR, floorR⟩ := ir row.right rightId fuel (Nat.le_trans (Nat.le_max_right ..) sizes)
      have lastHere : (runLast storage base (fuel + 1) root).map BitVec.toNat =
          some right.last.value := by
        simpa only [runLast, ← show row = readRow storage base root from rfl, ite_eq_right bitNZ]
          using lastR
      refine ⟨lastHere, ?_⟩
      have outside :
          (row.key ^^^ key ≠ 0 ∧ row.bit.toNat ≤ sourceLog2 (row.key ^^^ key).toNat) ↔
            Patricia.outside rep key.toNat split := by
        rw [sourceLog2_eq _ (row.key ^^^ key).isLt, Ne, wordZero, BitVec.toNat_xor, bit, stamp]
      have maskZero : key &&& mask row.bit = 0 ↔ key.toNat.testBit split = false := by
        rw [maskZero_iff key bitNZ, bit, Nat.add_sub_cancel]
      have greater : row.key > key ↔ key.toNat < rep := by rw [GT.gt, BitVec.lt_def, stamp]
      simp only [runFloor, ← show row = readRow storage base root from rfl, ite_eq_right rootNZ,
        ite_eq_right bitNZ, outside, greater, maskZero, Patricia.floorWord]
      split
      · split
        · rfl
        · exact lastHere
      · cases side : key.toNat.testBit split
        · simpa [side] using floorL
        · cases result : runFloor storage base key fuel row.right with
          | none => simp [result] at floorR
          | some value =>
            have word := Option.some.inj (show some value.toNat =
                some (right.floorWord key.toNat) from by simpa [result] using floorR)
            simp only [Bool.true_eq_false, ite_false, ite_true, bind, Option.bind]
            by_cases zero : value = 0
            · have modelZero : right.floorWord key.toNat = 0 :=
                word.symm.trans ((wordZero value).mp zero)
              rw [ite_eq_left zero, ite_eq_left modelZero]
              exact lastL
            · have modelNZ : right.floorWord key.toNat ≠ 0 :=
                fun h => zero ((wordZero value).mpr (word.trans h))
              rw [ite_eq_right zero, ite_eq_right modelNZ]
              exact congrArg some word

/-- The allocated packed read agrees with the unfolded floor word for every
word-sized probe. The lookup equality follows from the actual row reads. -/
theorem packed_floorLookup {tree : DecodedStore} {storage : Storage} {base key : Word}
    {root : Root} {shape : Option Patricia}
    (packed : TreeStorageRep tree storage base)
    (represented : StorageRoot tree root.toNat shape)
    (fuel : Nat) (enough : (shape.map depth).getD 0 ≤ fuel) :
    (runFloor storage base key fuel root).map BitVec.toNat =
      some (floorLookup shape key.toNat) := by
  cases shape with
  | none =>
    have zero : root.toNat = 0 := represented
    have rootZero : root = 0 := BitVec.eq_of_toNat_eq (by simpa using zero)
    cases fuel <;> simp [rootZero, runFloor, floorLookup]
  | some tree => exact (traversals packed represented root rfl fuel enough).2

/-- On a represented packed snapshot, the getter returns the word of the
greatest eligible timestamp, or zero when there is no eligible record. -/
theorem retained_floor {stores : WriterStores} {storage : Storage} {base : Word}
    {root : Root} {head : Nat} {shape : Option Patricia} {history : List Entry}
    (packed : TreeStorageRep stores.patricia storage base)
    (snapshot : Retained stores root.toNat head shape history) (timestamp : BitVec 48) :
    let selected := shape.bind (Patricia.floor timestamp.toNat)
    Floor timestamp.toNat history selected ∧
      ∀ fuel, (shape.map depth).getD 0 ≤ fuel →
        runFloor storage base (timestamp.zeroExtend 256) fuel root =
          some (BitVec.ofNat 256 (word selected)) := by
  have ⟨_, best, _, lookupWord, _⟩ := lookup_bounds snapshot.agrees timestamp.toNat
  refine ⟨best, ?_⟩
  intro fuel enough
  have read := packed_floorLookup (key := timestamp.zeroExtend 256) packed snapshot.reads fuel enough
  rw [BitVec.zeroExtend_eq_setWidth, BitVec.toNat_setWidth_of_le (by decide : 48 ≤ 256),
    lookupWord] at read
  cases result : runFloor storage base (timestamp.zeroExtend 256) fuel root with
  | none => simp [result] at read
  | some value =>
    have wordEq : value.toNat = word (shape.bind (Patricia.floor timestamp.toNat)) := by
      simpa only [result, Option.map_some, Option.some.injEq] using read
    apply congrArg some
    rw [← wordEq]
    exact BitVec.eq_of_toNat_eq (by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt value.isLt])

#print axioms packed_floorLookup
#print axioms retained_floor

end Inv41.FloorRead
