import Inv16ExistingFixExecution

set_option warningAsError true

namespace Inv16FreshRoot.ExistingFixExecution

open Getter SetterStorage
open AlreadyFixed (Universe)
open CoordinatorStorage (publicRead readRoot rootSlot)

private abbrev tree := CoordinatorStorage.Layout.fixedTree

/-- Only rows actually visited by this lookup, with the original storage
selecting the path. The zero-root and exhausted cases read no row. -/
def visited (storage : Storage) (base key : Word) : Nat → Root → List Root
  | 0, _ => []
  | fuel + 1, root =>
    if root = 0 then []
    else
      let row := readRow storage base root
      root :: if row.bit = 0 then [] else visited storage base key fuel (nextRoot row key)

theorem runTree_frame {before after : Storage} {base key : Word} {fuel : Nat} {root : Root}
    (rows : ∀ id ∈ visited before base key fuel root, readRow after base id = readRow before base id) :
    runTree after base key fuel root = runTree before base key fuel root := by
  induction fuel generalizing root with
  | zero => rfl
  | succ fuel ih =>
    by_cases empty : root = 0
    · simp [runTree, empty]
    · have row := rows root (by
        rw [visited, ite_eq_right empty]
        exact List.mem_cons_self)
      simp only [runTree, empty, ite_false, row]
      split
      · rfl
      · rename_i branch
        apply ih
        intro id mem
        apply rows id
        rw [visited, ite_eq_right empty]
        dsimp only
        rw [ite_eq_right branch]
        exact List.mem_cons_of_mem _ mem

/-- No counter agreement or unqueried index separation is needed for
one public read. Root, index and visited rows suffice. -/
theorem publicRead_frame {before after : Storage} {u : Universe} {q : Word}
    (root : readRoot after u = readRoot before u)
    (index : readIndex after tree q = readIndex before tree q)
    (rows : readIndex before tree q ≠ 0 →
      ∀ id ∈ visited before (tree + Layout.tree) ((readIndex before tree q).zeroExtend 256)
        257 (readRoot before u), readRow after (tree + Layout.tree) id =
        readRow before (tree + Layout.tree) id) :
    publicRead after u q = publicRead before u q := by
  unfold publicRead runQuestion
  rw [root, index]
  dsimp only
  split
  · rfl
  · rename_i nonzero
    rw [runTree_frame (rows nonzero)]

/-- The hit publication frames a retained query when its single
word is disjoint from the retained root, index and visited row words. -/
theorem hitQueryFrame {before : Storage} {parent u : Universe} {proposal : Lineage.Outcome}
    {q : Word}
    (rootAway : rootSlot u ≠ rootSlot (CoordinatorStorage.childKey parent (Inv16Coordinator.raw proposal)))
    (indexAway : indexSlot tree q ≠ rootSlot (CoordinatorStorage.childKey parent (Inv16Coordinator.raw proposal)))
    (rowsAway : readIndex before tree q ≠ 0 →
      ∀ id ∈ visited before (tree + Layout.tree) ((readIndex before tree q).zeroExtend 256)
        257 (readRoot before u), ∀ slot ∈ rowSlots tree id.toNat,
        slot ≠ rootSlot (CoordinatorStorage.childKey parent (Inv16Coordinator.raw proposal))) :
    publicRead (hitStore before parent proposal) u q = publicRead before u q := by
  rw [hitStore_eq]
  apply publicRead_frame (CoordinatorStorage.branchFrame rootAway)
  · exact congrArg (fun w => field 64 w 0) (CoordinatorStorage.wordFrame indexAway)
  · intro nonzero id visitedId
    have away := rowsAway nonzero id visitedId
    have keep (offset : Word)
        (member : rowBase tree id.toNat + offset ∈ rowSlots tree id.toNat) :=
      CoordinatorStorage.wordFrame (storage := before) (root := readRoot before parent) (away _ member)
    have key := keep Layout.key (by simp [rowSlots])
    have value := keep Layout.value (by simp [rowSlots])
    have links := keep Layout.links (by simp [rowSlots])
    let after := CoordinatorStorage.assignRoot before
      (CoordinatorStorage.childKey parent (Inv16Coordinator.raw proposal)) (readRoot before parent)
    change readRow after (tree + Layout.tree) id = readRow before (tree + Layout.tree) id
    have rowAddress : mappingSlot (id.zeroExtend 256) ((tree + Layout.tree) + Layout.nodes) =
        rowBase tree id.toNat := by simp [rowBase, treeBase]
    simp only [readRow, rowAddress]
    change Row.mk (after (rowBase tree id.toNat + Layout.key)) (after (rowBase tree id.toNat + Layout.value))
      (field 64 (after (rowBase tree id.toNat + Layout.links)) Layout.leftByte)
      (field 64 (after (rowBase tree id.toNat + Layout.links)) Layout.rightByte)
      (field 16 (after (rowBase tree id.toNat + Layout.links)) Layout.bitByte) = _
    rw [show after _ = _ from key, show after _ = _ from value, show after _ = _ from links]

#print axioms runTree_frame
#print axioms publicRead_frame
#print axioms hitQueryFrame

end Inv16FreshRoot.ExistingFixExecution
