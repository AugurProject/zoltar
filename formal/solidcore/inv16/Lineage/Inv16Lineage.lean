import Inv16LineageHistory

set_option warningAsError true

namespace Inv16FreshRoot.Lineage

open QuestionMap

private def yes : Outcome := ⟨1, by decide⟩

private def indices : Indices := ⟨1, fun q => if q = 42 then 1 else 0⟩

private def afterLeft : State :=
  ⟨indices, ⟨1, fun row => if row = 1 then ⟨1, 1, 0, 0, 0⟩ else ⟨0, 0, 0, 0, 0⟩⟩⟩

private def afterBoth : State :=
  ⟨indices, ⟨2, fun row => if row = 2 then ⟨1, 2, 0, 0, 0⟩
    else afterLeft.tree.nodes row⟩⟩

private theorem leftWrite : SetNonzero State.empty 0 42 1 afterLeft 1 := by
  apply SetNonzero.success (key := 1) (stop := 0) (seedRoot := 1)
    (path := []) (seedStore := afterLeft.tree)
  · decide
  · exact Or.inl rfl
  · rfl
  · exact .stop (by simp [stopsHere])
  · rfl
  · rfl

private theorem rightWrite : SetNonzero afterLeft 0 42 2 afterBoth 2 := by
  apply SetNonzero.success (key := 1) (stop := 0) (seedRoot := 2)
    (path := []) (seedStore := afterBoth.tree)
  · decide
  · exact Or.inl rfl
  · rfl
  · exact .stop (by simp [stopsHere])
  · rfl
  · rfl

/-- Two actual writes to one shared store, each using the same parent root. -/
theorem invalidAndYesSiblings :
    ∃ s : State, Path State.empty 0 [(42, invalid)] s 1 ∧
      Path State.empty 0 [(42, yes)] s 2 ∧
      Reads s 0 42 0 ∧ Reads s 1 42 1 ∧ Reads s 2 42 2 := by
  have left := Prepare.set (outcome := invalid) (emptyRootReads State.empty 42) leftWrite
  have right := Prepare.set (outcome := yes) (emptyRootReads afterLeft 42) rightWrite
  have leftHistory := QuestionMap.History.snoc .refl leftWrite
  have rightHistory := QuestionMap.History.snoc .refl rightWrite
  have leftPath := Path.advance left (Path.interleave rightHistory Path.nil)
  have rightPath := Path.interleave leftHistory (Path.advance right Path.nil)
  have valid := initializedHistoryValid (s := State.empty) .refl
  have rep : ∃ tree, Represents (allocatedPrefix State.empty.tree) 0 tree := ⟨.empty, .empty⟩
  have empty : Reads State.empty 0 42 (storedWord none) := emptyRootReads _ _
  exact ⟨afterBoth, leftPath, rightPath, emptyRootReads _ _,
    (leftPath.firstWrite valid rep empty).2.2, (rightPath.firstWrite valid rep empty).2.2⟩

/-- All four catalogue clauses in the decoded model. The first clause starts
    at the empty root and computes the first proposal from the path alone.
    The second applies at any already fixed tip of an initialized store. -/
theorem decodedCatalogue :
    (∀ {s t : State} {tip q : Nat} {edges : List Edge},
      QuestionMap.History State.empty s → Path s 0 edges t tip →
      Reads t tip q (storedWord (firstProposal q edges))) ∧
    (∀ {s t u : State} {root tip next q : Nat} {edges : List Edge} {old proposal : Outcome},
      QuestionMap.History State.empty s → ValidInput s.tree root →
      Reads s root q (storedWord (some old)) → Path s root edges t tip →
      Prepare t tip (q, proposal) u next →
      u = t ∧ next = tip ∧ Reads u next q (storedWord (some old))) ∧
    (storedWord (some invalid) = 1 ∧ storedWord none = 0 ∧
      decodeWord 1 = some invalid ∧ decodeWord 0 = none) ∧
    (∃ (s : State) (other : Outcome), other.val ≠ 0 ∧
      Path State.empty 0 [(42, invalid)] s 1 ∧ Path State.empty 0 [(42, other)] s 2 ∧
      Reads s 0 42 0 ∧ Reads s 1 42 1 ∧ Reads s 2 42 (storedWord (some other))) := by
  refine ⟨?_, ?_, ⟨rfl, rfl, decodeStoredWord (some invalid), decodeStoredWord none⟩, ?_⟩
  · intro s t tip q edges history path
    exact (path.firstWrite (initializedHistoryValid history) ⟨.empty, .empty⟩
      (old := none) (emptyRootReads s q)).2.2
  · intro s t u root tip next q edges old proposal history rootValid fixed path prepare
    have read := (path.firstWriteFromValid (initializedHistoryValid history) rootValid fixed).2.2
    change Reads t tip q (storedWord (some old)) at read
    obtain ⟨rfl, rfl⟩ := prepare.fixedUsesParent read (by simp [storedWord])
    exact ⟨rfl, rfl, read⟩
  · obtain ⟨s, left, right, parentRead, leftRead, rightRead⟩ := invalidAndYesSiblings
    exact ⟨s, yes, by decide, left, right, parentRead, leftRead, rightRead⟩

#print axioms decodedCatalogue
#print axioms invalidAndYesSiblings

end Inv16FreshRoot.Lineage
