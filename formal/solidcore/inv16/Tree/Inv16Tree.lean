import Inv16Preservation

set_option warningAsError true

namespace Inv16FreshRoot

/-- A successful nonzero update fits the descent buffer, extends the original
    rows, produces a valid nonempty root, and changes just the selected lookup. -/
theorem successfulInsertionTree {s seedStore t : DecodedStore}
    {root stop key value seedRoot new : Nat} {path : List Nat}
    (valid : ValidInput s root) (keyWidth : key < 2 ^ 256) (insert : value ≠ 0)
    (descent : Descent s key root path stop)
    (seed : insertAtStop s stop key value = some (seedRoot, seedStore))
    (success : runPops key path.reverse (seedRoot, seedStore) = some (new, t)) :
    path.length ≤ 256 ∧
    (∀ pushed parent remaining, path = pushed ++ parent :: remaining → pushed.length < 256) ∧
    RowsExtend s t ∧ new ≠ 0 ∧ ValidInput t new ∧
    ∃ bound, ∀ fuel, bound ≤ fuel →
      lookup (allocatedPrefix t) key fuel new = some value ∧
      ∀ q, q ≠ key → lookup (allocatedPrefix t) q fuel new =
        lookup (allocatedPrefix s) q fuel root := by
  obtain ⟨tree, represented⟩ := valid.representsBelow
  have fits := descent.fitsBuffer represented
  obtain ⟨stopConditions, rebuildConditions, _⟩ :=
    validInputDischargesReversePops valid keyWidth descent seed
  obtain ⟨frame, nonzero, validNew⟩ :=
    successfulInsertionPreservesValidInput valid keyWidth descent seed success
  have lookups :=
    (successfulInsertionPreservesPointLookups insert fits descent stopConditions seed
      rebuildConditions success).2
  exact ⟨fits, fun _ _ _ next => descent.pushIndex_lt represented next,
    frame, nonzero, validNew, lookups⟩

#print axioms successfulInsertionTree

end Inv16FreshRoot
