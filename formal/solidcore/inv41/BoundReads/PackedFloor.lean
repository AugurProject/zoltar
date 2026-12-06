import Inv41FloorRead

namespace Inv41.BoundReads

open Inv16FreshRoot Inv16FreshRoot.Getter

/-- The physical leaf reached by the source's right-link descent. -/
def lastLeaf (storage : Storage) (base : Word) : Nat → Root → Option Root
  | 0, _ => none
  | fuel + 1, root =>
    let row := readRow storage base root
    if row.bit = 0 then some root else lastLeaf storage base fuel row.right

/-- The physical leaf supplying the return. Outer none means fuel exhaustion,
    and inner none means the traversal returned the zero sentinel. -/
def floorLeaf (storage : Storage) (base key : Word) : Nat → Root → Option (Option Root)
  | 0, root => if root = 0 then some none else none
  | fuel + 1, root =>
    if root = 0 then some none else
      let row := readRow storage base root
      if row.bit = 0 then some (if row.key ≤ key then some root else none)
      else
        let different := row.key ^^^ key
        if different ≠ 0 ∧ row.bit.toNat ≤ FloorRead.sourceLog2 different.toNat then
          if row.key > key then some none else (lastLeaf storage base (fuel + 1) root).map some
        else if key &&& mask row.bit = 0 then floorLeaf storage base key fuel row.left
        else do
          let found ← floorLeaf storage base key fuel row.right
          if (found.map (fun id => (readRow storage base id).value)).getD 0 = 0 then
            (lastLeaf storage base fuel row.left).map some
          else some found

private theorem lastLeaf_value (storage : Storage) (base : Word) (fuel : Nat) (root : Root) :
    (lastLeaf storage base fuel root).map (fun id => (readRow storage base id).value) =
      FloorRead.runLast storage base fuel root := by
  induction fuel generalizing root with
  | zero => rfl
  | succ fuel ih =>
    simp only [lastLeaf, FloorRead.runLast]
    split
    · rfl
    · exact ih _

/-- Projecting the chosen physical leaf's payload gives exactly the existing
    packed floor execution, including the zero-controlled sibling fallback. -/
theorem floorLeaf_value (storage : Storage) (base key : Word) (fuel : Nat) (root : Root) :
    (floorLeaf storage base key fuel root).map
      (fun found => (found.map (fun id => (readRow storage base id).value)).getD 0) =
      FloorRead.runFloor storage base key fuel root := by
  induction fuel generalizing root with
  | zero => by_cases zero : root = 0 <;> simp [floorLeaf, FloorRead.runFloor, zero]
  | succ fuel ih =>
    simp only [floorLeaf, FloorRead.runFloor]
    split
    · rfl
    · split
      · split <;> rfl
      · split
        · split
          · rfl
          · simpa only [Option.map_map, Function.comp_def, Option.map_some, Option.getD_some]
              using lastLeaf_value storage base (fuel + 1) root
        · split
          · exact ih _
          · rw [← ih]
            cases result : floorLeaf storage base key fuel (readRow storage base root).right with
            | none => rfl
            | some found =>
              simp only [bind, Option.bind, Option.map_some]
              split
              · simpa only [Option.map_map, Function.comp_def, Option.map_some, Option.getD_some]
                  using lastLeaf_value storage base fuel (readRow storage base root).left
              · rfl

def leafEntry (storage : Storage) (base : Word) (id : Root) : Entry :=
  let row := readRow storage base id
  ⟨row.key.toNat, row.value.toNat⟩

/-- A hit identifies a physical leaf and both of its decoded fields. -/
def PackedFloorSelection (storage : Storage) (base key : Word) (fuel : Nat) (root : Root) :
    Option Entry → Prop
  | none => floorLeaf storage base key fuel root = some none
  | some e => ∃ id, floorLeaf storage base key fuel root = some (some id) ∧
      (readRow storage base id).bit = 0 ∧ leafEntry storage base id = e

private theorem readAllocated {tree : DecodedStore} {storage : Storage} {base : Word}
    (packed : TreeStorageRep tree storage base) {root : Root} {node : Node}
    (read : allocatedPrefix tree root.toNat = some node) :
    (readRow storage base root).toModel.decode = node := by
  rw [packed] at read
  unfold allocatedPrefix at read
  split at read
  · simpa [decodeTree] using read
  · contradiction

private theorem traversals {tree : DecodedStore} {storage : Storage} {base key : Word}
    (packed : TreeStorageRep tree storage base) {id : Nat} {shape : Patricia}
    (represented : Unfolds (allocatedPrefix tree) id shape)
    (valid : shape.Valid)
    (nonzero : ∀ e ∈ shape.entries, e.value ≠ 0)
    (root : Root) (rootId : root.toNat = id) (fuel : Nat) (enough : FloorRead.depth shape ≤ fuel) :
    (∃ found, lastLeaf storage base fuel root = some found ∧
      (readRow storage base found).bit = 0 ∧ leafEntry storage base found = shape.last) ∧
    PackedFloorSelection storage base key fuel root (shape.floor key.toNat) := by
  induction represented generalizing root fuel with
  | @leaf id k v nz read =>
    have rootNZ : root ≠ 0 := fun h => nz (by simpa [h] using rootId.symm)
    have decoded := readAllocated packed (rootId ▸ read)
    unfold Row.toModel StorageNode.decode at decoded
    split at decoded
    · rename_i bitNat
      cases decoded
      have bit : (readRow storage base root).bit = 0 :=
        BitVec.eq_of_toNat_eq (by simpa using bitNat)
      cases fuel with
      | zero => simp [FloorRead.depth] at enough
      | succ fuel =>
        refine ⟨⟨root, by simp [lastLeaf, bit], bit, rfl⟩, ?_⟩
        simp only [Patricia.floor]
        split
        · rename_i eligible
          exact ⟨root, by simp only [floorLeaf, ite_eq_right rootNZ, ite_eq_left bit, BitVec.le_def, ite_eq_left eligible], bit, rfl⟩
        · rename_i ineligible
          simp only [PackedFloorSelection, floorLeaf, ite_eq_right rootNZ, ite_eq_left bit, BitVec.le_def, ite_eq_right ineligible]
    · contradiction
  | @branch id rep branchBit l r left right nz read _ _ il ir =>
    have rootNZ : root ≠ 0 := fun h => nz (by simpa [h] using rootId.symm)
    cases valid with | branch validL validR _ _ =>
    let row := readRow storage base root
    have decoded : row.toModel.decode = .branch rep (branchBit + 1) l r :=
      readAllocated packed (rootId ▸ read)
    unfold Row.toModel StorageNode.decode at decoded
    split at decoded
    · contradiction
    · rename_i bitNZ
      obtain ⟨stamp, bit, leftId, rightId⟩ := Node.branch.inj decoded
      change row.key.toNat = rep at stamp
      change row.bit.toNat = branchBit + 1 at bit
      have live : row.bit ≠ 0 := fun zero => bitNZ (by simp [zero])
      cases fuel with
      | zero => simp [FloorRead.depth] at enough
      | succ fuel =>
        have sizes : max (FloorRead.depth left) (FloorRead.depth right) ≤ fuel := by
          simpa [FloorRead.depth] using enough
        have leftNZ : ∀ e ∈ left.entries, e.value ≠ 0 :=
          fun e he => nonzero e (List.mem_append_right _ he)
        have rightNZ : ∀ e ∈ right.entries, e.value ≠ 0 :=
          fun e he => nonzero e (List.mem_append_left _ he)
        obtain ⟨⟨lastL, readL, bitL, entryL⟩, floorL⟩ :=
          il validL leftNZ row.left leftId fuel (Nat.le_trans (Nat.le_max_left ..) sizes)
        obtain ⟨⟨lastR, readR, bitR, entryR⟩, floorR⟩ :=
          ir validR rightNZ row.right rightId fuel (Nat.le_trans (Nat.le_max_right ..) sizes)
        have lastHere : lastLeaf storage base (fuel + 1) root = some lastR := by
          simpa only [lastLeaf, ← show row = readRow storage base root from rfl, ite_eq_right live] using readR
        refine ⟨⟨lastR, lastHere, bitR, entryR⟩, ?_⟩
        have outside :
            (row.key ^^^ key ≠ 0 ∧ row.bit.toNat ≤ FloorRead.sourceLog2 (row.key ^^^ key).toNat) ↔
              Patricia.outside rep key.toNat branchBit := by
          rw [FloorRead.sourceLog2_eq _ (row.key ^^^ key).isLt, Ne,
            ← BitVec.toNat_inj, BitVec.toNat_xor, stamp, bit]
          rfl
        have maskZero : key &&& mask row.bit = 0 ↔ key.toNat.testBit branchBit = false := by
          rw [maskZero_iff key live, bit, Nat.add_sub_cancel]
        have greater : row.key > key ↔ key.toNat < rep := by rw [GT.gt, BitVec.lt_def, stamp]
        have step : floorLeaf storage base key (fuel + 1) root =
            if Patricia.outside rep key.toNat branchBit then
              if key.toNat < rep then some none else some (some lastR)
            else if key.toNat.testBit branchBit = false then floorLeaf storage base key fuel row.left
            else (floorLeaf storage base key fuel row.right).bind (fun found =>
              if (found.map (fun id => (readRow storage base id).value)).getD 0 = 0 then
                some (some lastL)
              else some found) := by
          simp only [floorLeaf, ← show row = readRow storage base root from rfl, ite_eq_right rootNZ,
            ite_eq_right live, outside, greater, maskZero, lastHere, readL, Option.map_some, bind]
        simp only [Patricia.floor]
        split
        · rename_i out
          by_cases below : key.toNat < rep
          · simp [below, PackedFloorSelection, step, out]
          · rw [ite_eq_right below]
            exact ⟨lastR, by simp [step, out, below], bitR, entryR⟩
        · rename_i inside
          cases side : key.toNat.testBit branchBit
          · have same : floorLeaf storage base key (fuel + 1) root =
                floorLeaf storage base key fuel row.left := by simp [step, inside, side]
            cases selected : left.floor key.toNat <;>
              simpa [selected, PackedFloorSelection, same] using floorL
          · cases selected : right.floor key.toNat with
            | none =>
              rw [selected] at floorR
              change PackedFloorSelection storage base key (fuel + 1) root (some left.last)
              change floorLeaf storage base key fuel row.right = some none at floorR
              exact ⟨lastL, by simp [step, inside, side, floorR], bitL, entryL⟩
            | some e =>
              rw [selected] at floorR
              obtain ⟨found, readFound, bitFound, entryFound⟩ := floorR
              have best := Patricia.floor_best key.toNat validR
              rw [selected] at best
              have nonzeroWord : (readRow storage base found).value ≠ 0 := by
                intro zero
                exact rightNZ e best.1 (by rw [← entryFound]; simp [leafEntry, zero])
              simpa only [side, ite_true, Option.or] using
                (show PackedFloorSelection storage base key (fuel + 1) root (some e) from
                  ⟨found, by
                    simp only [step, ite_eq_right inside, side, Bool.true_eq_false, ite_false, readFound,
                      Option.bind_some, Option.map_some, Option.getD_some, ite_eq_right nonzeroWord],
                    bitFound, entryFound⟩)

theorem packed_floor_selection {tree : DecodedStore} {storage : Storage} {base key : Word}
    {root : Root} {shape : Option Patricia}
    (packed : TreeStorageRep tree storage base)
    (represented : StorageRoot tree root.toNat shape)
    (valid : ValidRoot shape)
    (nonzero : ∀ e ∈ floorEntries shape, e.value ≠ 0)
    (fuel : Nat) (enough : (shape.map FloorRead.depth).getD 0 ≤ fuel) :
    PackedFloorSelection storage base key fuel root (shape.bind (Patricia.floor key.toNat)) := by
  cases shape with
  | none =>
    have zero : root.toNat = 0 := represented
    have rootZero : root = 0 := BitVec.eq_of_toNat_eq (by simpa using zero)
    cases fuel <;> simp [PackedFloorSelection, floorLeaf, rootZero]
  | some shape => exact (traversals packed represented valid nonzero root rfl fuel enough).2

#print axioms floorLeaf_value
#print axioms packed_floor_selection

end Inv41.BoundReads
