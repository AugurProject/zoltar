import Installation

namespace Inv11.JournalKeys.Examples

open ChildSlots (Request nativeKey Separate)
open GrossShare (Seal)

private def left : Request := ⟨1, 0⟩
private def right : Request := ⟨2, 0⟩
private def seals (source : Nat) : Seal := ⟨source + 2, 1, 2, 1⟩

private def before : List Occurrence :=
  [.slot (.prepare left), .slot (.choose 2 ⟨20, 0, 9, 3⟩),
   .slot (.choose 1 ⟨11, 0, 7, 1⟩), .slot (.prepare left),
   .slot (.choose 1 ⟨12, 0, 8, 1⟩)]

private def leftRead : Query := ⟨left, 1⟩
private def laterRead : Query := ⟨left, 2⟩
private def more : Occurrence := .slot (.choose 1 ⟨13, 0, 6, 1⟩)
private def laterPrefix := before ++ [.query leftRead, more]
private def history : List Occurrence := before ++ [.query leftRead, more, .query laterRead]

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem native_two_source_check : check nativeKey history = true := by decide +kernel

theorem native_two_source_separation : Separate nativeKey (scope history) :=
  check_separate native_two_source_check

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem native_two_source_readback :
    let allocation := fun cut =>
      let src := ChildSlots.grossSource nativeKey seals left.source
      let choices := (events cut).filterMap (ChildSlots.project left.source)
      Inv11.run (GrossShare.snapshot src.observation) (nativeKey left)
        (choices.map (GrossShare.allocationChoice src))
    (allocation before).parentCash = 1 ∧ (allocation laterPrefix).parentCash = 2 := by
  have early := gross_readback before [more, .query laterRead] leftRead seals native_two_source_check
    (by unfold Query.Observed; decide +kernel)
    ⟨by decide, by decide, by
      intro choice member
      simp [events, before, leftRead, left, ChildSlots.project] at member
      rcases member with rfl | rfl <;> decide⟩
  have late := gross_readback laterPrefix [] laterRead seals native_two_source_check
    (by unfold Query.Observed; decide +kernel)
    ⟨by decide, by decide, by
      intro choice member
      simp [events, before, laterPrefix, more, laterRead, left, ChildSlots.project] at member
      rcases member with rfl | rfl | rfl <;> decide⟩
  exact ⟨(congrArg Allocation.parentCash early.2).symm, (congrArg Allocation.parentCash late.2).symm⟩

-- Exercise same-source aliases with a small key model, using repeated prepares and choices.
private def aliasKey (r : Request) : Nat := r.source * 2 + r.outcome % 2

theorem same_source_alias_check :
    let a : Request := ⟨1, 2⟩
    let h := before ++ [.slot (.prepare a), .slot (.choose 1 ⟨13, 2, 6, 1⟩), .query ⟨a, 2⟩]
    check aliasKey h = true ∧
      (ChildSlots.run aliasKey seals (events h)).preparedBy (aliasKey a) = some left ∧
      (ChildSlots.run aliasKey seals (events h)).counters (aliasKey a) = ⟨21, 3, 2⟩ := by decide

private def receipts : List Installation :=
  [⟨8, 20, left, nativeKey left, 81⟩, ⟨8, 21, right, nativeKey right, 82⟩]

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem native_creation_and_reuse :
    (NativePrepare.mk 20 left 0 81).check 8 receipts = true ∧
    (NativePrepare.mk 24 right 82 82).check 8 receipts = true := by decide +kernel

#print axioms native_two_source_check
#print axioms native_two_source_separation
#print axioms native_two_source_readback
#print axioms same_source_alias_check
#print axioms native_creation_and_reuse

end Inv11.JournalKeys.Examples
