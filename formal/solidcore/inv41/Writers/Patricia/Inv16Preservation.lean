import Inv16ValidPops
import Inv16PathBound

set_option warningAsError true

namespace Inv16FreshRoot

theorem ValidPatricia.representsBelow {s : DecodedStore} {id rep bit ceiling : Nat}
    (valid : ValidPatricia (allocatedPrefix s) id rep bit) (bound : bit ≤ ceiling) :
    ∃ tree, RepresentsBelow s ceiling id tree := by
  induction valid generalizing ceiling with
  | leaf _ read _ => exact ⟨.leaf, .leaf read⟩
  | branch _ read _ _ leftBound rightBound _ _ _ _ leftIH rightIH =>
    obtain ⟨leftTree, left⟩ := leftIH leftBound
    obtain ⟨rightTree, right⟩ := rightIH rightBound
    exact ⟨.branch leftTree rightTree, .branch (Nat.succ_pos _) bound read left right⟩

theorem ValidInput.representsBelow {s : DecodedStore} {id : Nat} (valid : ValidInput s id) :
    ∃ tree, RepresentsBelow s 256 id tree := by
  rcases valid with rfl | ⟨rep, bit, tree⟩
  · exact ⟨.empty, .empty⟩
  · apply tree.representsBelow
    cases tree with
    | leaf => exact Nat.zero_le _
    | branch _ _ _ _ _ _ _ _ _ width => exact width

/-- After seeding and popping the descent stack, the result satisfies the same
    invariant as the input. Successful initialization is included at root zero. -/
theorem successfulInsertionPreservesValidInput {s seedStore t : DecodedStore}
    {root stop key value seedRoot new : Nat} {path : List Nat}
    (valid : ValidInput s root) (keyWidth : key < 2 ^ 256)
    (descent : Descent s key root path stop)
    (seed : insertAtStop s stop key value = some (seedRoot, seedStore))
    (success : runPops key path.reverse (seedRoot, seedStore) = some (new, t)) :
    RowsExtend s t ∧ new ≠ 0 ∧ ValidInput t new := by
  obtain ⟨frame, rep, bit, rebuilt, _⟩ :=
    (validInputDischargesReversePops valid keyWidth descent seed).2.2 new t success
  refine ⟨frame, ?_, Or.inr ⟨rep, bit, rebuilt⟩⟩
  cases rebuilt with
  | leaf nonzero => exact nonzero
  | branch nonzero => exact nonzero

theorem successfulEmptyInitializationValidInput {s t : DecodedStore}
    {key value new : Nat} (keyWidth : key < 2 ^ 256)
    (success : insertAtStop s 0 key value = some (new, t)) :
    RowsExtend s t ∧ new ≠ 0 ∧ ValidInput t new :=
  successfulInsertionPreservesValidInput (Or.inl rfl) keyWidth
    (.stop (Or.inl rfl)) success rfl

#print axioms ValidPatricia.representsBelow
#print axioms ValidInput.representsBelow
#print axioms successfulInsertionPreservesValidInput
#print axioms successfulEmptyInitializationValidInput

end Inv16FreshRoot
