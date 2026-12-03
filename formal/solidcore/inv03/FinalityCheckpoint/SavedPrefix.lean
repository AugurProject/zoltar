import WriterHistory

namespace Inv03.FinalityCheckpoint

open MaturityLeaf MaturityPersistence

/-- The prior cutoff is a history variable; the saved word and minimum
timestamp are book fields. A fresh zero word agrees with cutoff zero. -/
inductive SavedHistory : Store → Id → List DeadlineRow → Key → Word → Key → Prop where
  | initial : SavedHistory MaturityInitial.initialStore MaturityInitial.initialRoot [] 0 0 0
  | newSlot {s root rows prior saved minimum} :
      SavedHistory s root rows prior saved minimum →
      SavedHistory s root (⟨0,0⟩ :: rows) prior saved minimum
  | edit {s root next out left right prior saved minimum} (old fresh : DeadlineRow) (freeze : Bool) :
      SavedHistory s root (left ++ old :: right) prior saved minimum →
      Inv42.Runs (writerUpdates old.key fresh.key old.units fresh.units false freeze) s root next out →
      (old.key = 0 ∨ prior < old.key) →
      (freeze = true ∨ fresh.key = 0 ∨ prior < fresh.key) →
      SavedHistory next out (if freeze then left ++ right else left ++ fresh :: right) prior saved minimum
  | checkpoint {s root rows prior saved minimum} (clock cut : Key) (answer : Amounts) :
      SavedHistory s root rows prior saved minimum →
      minimum < clock → cut.toNat + 1 = clock.toNat → prior ≤ cut →
      pinnedPrefix s cut 25 root = some answer →
      SavedHistory s root rows cut answer.units minimum
  | early {s root rows prior saved minimum} (clock : Key) :
      SavedHistory s root rows prior saved minimum → clock ≤ minimum →
      SavedHistory s root rows prior saved minimum
  | child {s root rows prior saved minimum} (sealedClock : Key) :
      SavedHistory s root rows prior saved minimum →
      SavedHistory s root rows prior saved sealedClock
  | reverted {s root rows prior saved minimum} :
      SavedHistory s root rows prior saved minimum → SavedHistory s root rows prior saved minimum

theorem saved_correspondence {s root rows prior saved minimum}
    (hist : SavedHistory s root rows prior saved minimum) :
    WriterHistory s root rows ∧ (pinnedPrefix s prior 25 root).map Amounts.units = some saved := by
  induction hist with
  | initial => exact ⟨.initial, writer_history_prefix .initial 0⟩
  | newSlot _ ih => exact ⟨.newSlot ih.1, ih.2⟩
  | edit old fresh freeze _ run oldPending newPending ih =>
    exact ⟨.write old fresh freeze ih.1 run,
      (pending_edit_preserves_cut old fresh freeze _ ih.1 run oldPending newPending).trans ih.2⟩
  | checkpoint clock cut answer _ _ _ _ query ih =>
    exact ⟨ih.1, by rw [query]; rfl⟩
  | early _ _ _ ih | child _ _ ih | reverted _ ih => exact ih

theorem saved_batch {s root rows prior saved minimum}
    (hist : SavedHistory s root rows prior saved minimum)
    (clock cut : Key) (forward : prior ≤ cut) (active : minimum < clock)
    (cutoff : cut.toNat + 1 = clock.toNat) (total : Nat)
    (book : OperandCaps.BookHistory total (((rows.map (classify prior)).filterMap liveSlot).map Slot.units)) :
    ∃ answer, pinnedPrefix s cut 25 root = some answer ∧
      SavedHistory s root rows cut answer.units minimum ∧
      OperandCaps.BookHistory (total - (answer.units - saved).toNat)
        (((rows.map (classify prior)).filterMap liveSlot).map (remaining · clock.toNat minimum.toNat)) := by
  obtain ⟨writers, savedRead⟩ := saved_correspondence hist
  have increasing := BitVec.lt_def.mp active
  obtain ⟨word, readUnits, updated⟩ :=
    batch_from_history writers prior cut forward minimum.toNat total (by omega) saved savedRead book
  cases query : pinnedPrefix s cut 25 root with
  | none => simp [query] at readUnits
  | some answer =>
    have same : answer.units = word := by simpa [query] using readUnits
    refine ⟨answer, rfl, .checkpoint clock cut answer hist active cutoff forward query, ?_⟩
    simpa only [same, ← cutoff] using updated

private def firstStore := allocate MaturityInitial.initialStore 3 ⟨7, 0⟩

/-- After sealing at four, a child copies the seven-unit saved prefix.
The next active checkpoint observes the same seven and debits zero. -/
theorem child_repeat_checkpoint :
    SavedHistory firstStore 1 [⟨3, 7⟩] 4 7 4 ∧
    ∃ a b : Amounts, pinnedPrefix firstStore 3 25 1 = some a ∧
      pinnedPrefix firstStore 4 25 1 = some b ∧ a.units.toNat = 7 ∧ (b.units - a.units).toNat = 0 := by
  have writes : Inv42.Runs (writerUpdates 0 3 0 7 false false)
      MaturityInitial.initialStore 0 firstStore 1 :=
    .step rfl (.step rfl (.start _ _))
  have start : SavedHistory firstStore 1 [⟨3, 7⟩] 0 0 0 :=
    .edit (left := []) (right := []) ⟨0, 0⟩ ⟨3, 7⟩ false (.newSlot .initial) writes
      (by decide) (by decide)
  have funded : OperandCaps.BookHistory 7 [7] :=
    .mint (left := []) (right := []) (added := 7) (supply := 0) (.zeroSlot .fresh) (by decide)
  obtain ⟨first, firstRead, sealedState, _⟩ :=
    saved_batch start 4 3 (by decide) (by decide) rfl 7 funded
  have observed : pinnedPrefix firstStore 3 25 1 = some ⟨7, 0⟩ := by decide
  rw [observed] at firstRead
  cases firstRead
  have child := SavedHistory.child 4 sealedState
  have early := SavedHistory.early 4 child (by decide)
  have book : OperandCaps.BookHistory 0 [] := .fresh
  obtain ⟨ans, actual, closed, _⟩ := saved_batch early 5 4 (by decide) (by decide) rfl 0 book
  have expected : pinnedPrefix firstStore 4 25 1 = some ⟨7, 0⟩ := by decide
  rw [expected] at actual
  cases actual
  exact ⟨closed, _, _, observed, expected, rfl, rfl⟩

#print axioms child_repeat_checkpoint
#print axioms saved_correspondence
#print axioms saved_batch

end Inv03.FinalityCheckpoint
