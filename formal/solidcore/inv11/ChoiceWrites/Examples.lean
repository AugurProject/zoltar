import ChoiceSource

namespace Inv11.ChoiceWrites.Examples

private def position (rep : Nat) : Inv12.ExportInventory.Account :=
  ⟨rep, 2, 2, 1, 17⟩

private def choice (owner child outcome rep : Nat) : Input :=
  ⟨1, outcome, owner, child, position rep, 11000 + owner, 7, 8⟩

private def importReceipt (i : Input) : Import := fun s args =>
  decide (args = ⟨i.child, i.owner, i.position, i.target⟩ ∧
    args.position.remaining < args.position.commitment ∧
    (args.position.batch ≠ 0 ∨ args.position.remaining = 0) ∧
    s.choice i.source i.owner = ⟨i.outcome, true⟩)

private def run (s : Storage) (i : Input) : Option Storage :=
  execute i (importReceipt i) s

private def reads (s : Storage) (child : Nat) : ChildSlots.Counters × Nat :=
  (s.counters child, s.assignedCash 1)

-- A, B, A by distinct callers. The last choice reads A's previous cash of 1
-- and replaces it with 3. B stays at 1. Three individual floors would sum to 3.
theorem interleaved :
    (do
      let s₁ ← run initial (choice 11 8 0 7)
      let s₂ ← run s₁ (choice 12 9 1 8)
      let s₃ ← run s₂ (choice 13 8 0 9)
      pure (reads s₁ 8, reads s₂ 8, reads s₃ 8, reads s₃ 9,
        s₃.choice 1 11, s₃.choice 1 12, s₃.choice 1 13)) =
    some ((⟨7, 2, 1⟩, 1), (⟨7, 2, 1⟩, 2), (⟨16, 4, 3⟩, 4), (⟨8, 2, 1⟩, 4),
      ⟨0, true⟩, ⟨1, true⟩, ⟨0, true⟩) := rfl

theorem rejected_retirement_target :
    let i := choice 11 8 0 7
    (run initial {i with position := {i.position with commitment := 1}}).isNone = true ∧
    (run initial {i with position := {i.position with batch := 0}}).isNone = true := by decide

theorem rejected_import :
    (execute (choice 11 8 0 7) (fun _ _ => false) initial).isNone = true := by decide

theorem rejected_subtraction :
    let before := initial.setParentCash 8 2
    (run before (choice 11 8 0 7)).isNone = true := by decide

theorem checked_arithmetic :
    mulDiv (2^255) 4 4 = some (2^255) ∧
    mulDiv (2^255) 4 2 = none ∧ mulDiv 1 1 0 = none ∧
    (run (initial.setBacking 8 (WordLimit - 1)) (choice 11 8 0 7)).isNone = true ∧
    (run (initial.setAssignedCash 1 (WordLimit - 1)) (choice 11 8 0 7)).isNone = true := by decide

#print axioms interleaved
#print axioms rejected_retirement_target
#print axioms rejected_import
#print axioms rejected_subtraction
#print axioms checked_arithmetic

end Inv11.ChoiceWrites.Examples
