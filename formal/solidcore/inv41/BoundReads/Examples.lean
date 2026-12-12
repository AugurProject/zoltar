import Inv41BoundReads

namespace Inv41.BoundReads

open Inv16FreshRoot.Getter

private def selectionAt (storage : Storage) (probe : BitVec 48) (id : Root) (e : Entry) : Prop :=
  floorLeaf storage Layout.treeSlot (probe.zeroExtend 256) 2
      (arrayRoot storage Layout.rootsSlot 0) = some (some id) ∧
    (readRow storage Layout.treeSlot id).bit = 0 ∧ leafEntry storage Layout.treeSlot id = e

/-- A packed pre-state specified by its decoded array root and node reads.
    Exact probes choose distinct physical leaves despite identical returns.
    Probe 6 exercises the zero-controlled fallback from the right. -/
theorem repeated_payload_leaves (storage : Storage)
    (inBounds : (0 : Word).toNat < (storage Layout.rootsSlot).toNat)
    (root : arrayRoot storage Layout.rootsSlot 0 = 3#64)
    (left : readRow storage Layout.treeSlot 1#64 = ⟨4, 9, 0, 0, 0⟩)
    (right : readRow storage Layout.treeSlot 2#64 = ⟨7, 9, 0, 0, 0⟩)
    (branch : readRow storage Layout.treeSlot 3#64 = ⟨4, 0, 1, 2, 2⟩) :
    selectionAt storage 4 1 ⟨4, 9⟩ ∧ selectionAt storage 7 2 ⟨7, 9⟩ ∧
    selectionAt storage 6 1 ⟨4, 9⟩ ∧ publicFloor storage 0 4 2 = some 9 ∧
    publicFloor storage 0 7 2 = some 9 ∧ publicFloor storage 0 6 2 = some 9 := by
  simp only [selectionAt, leafEntry, publicFloor, ite_eq_left inBounds, root]
  simp [floorLeaf, lastLeaf, FloorRead.runFloor, FloorRead.runLast, branch, left, right, mask,
    FloorRead.sourceLog2]
  decide

#print axioms repeated_payload_leaves

end Inv41.BoundReads
