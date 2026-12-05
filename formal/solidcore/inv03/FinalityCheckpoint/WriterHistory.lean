import IndexWriter

namespace Inv03.FinalityCheckpoint

open MaturityLeaf MaturityPrefix MaturityMismatch MaturityPersistence RetainedRebuild SameModel

structure DeadlineRow where
  key : Key
  units : Nat

def DeadlineRow.slot (row : DeadlineRow) : Slot := ⟨row.units, row.key.toNat⟩

def rowSum (rows : List DeadlineRow) (cut : Nat) : Word :=
  (rows.map (fun q => slotRead q.slot cut)).sum

private theorem row_at (left right : List DeadlineRow) (row : DeadlineRow) (cut : Nat) :
    rowSum (left ++ row :: right) cut = rowSum (left ++ right) cut + slotRead row.slot cut := by
  simp only [rowSum, List.map_append, List.map_cons, List.sum_append, List.sum_cons]
  rw [BitVec.add_assoc, BitVec.add_comm (slotRead _ _) _]

/-- Rows enumerate indexed contributions, including entries already counted by a batch freeze. An individual freeze
removes its contribution. A batch freeze leaves the root intact. -/
inductive WriterHistory : Store → Id → List DeadlineRow → Prop where
  | initial : WriterHistory MaturityInitial.initialStore MaturityInitial.initialRoot []
  | newSlot {s root rows} : WriterHistory s root rows → WriterHistory s root (⟨0,0⟩ :: rows)
  | write {s next root out left right} (old fresh : DeadlineRow) (freeze : Bool) :
      WriterHistory s root (left ++ old :: right) →
      Inv42.Runs (writerUpdates old.key fresh.key old.units fresh.units false freeze) s root next out →
      WriterHistory next out (if freeze then left ++ right else left ++ fresh :: right)
  | rollback {s root rows next out tentative} : WriterHistory s root rows →
      Inv42.Runs tentative s root next out → WriterHistory s root rows

theorem writer_history_model {s root rows} (hist : WriterHistory s root rows) :
    ∃ entries, Model s 25 root entries ∧ (s.nodes 0).amounts = zero ∧
      ∀ cut : Key, (sum (through entries cut)).units = rowSum rows cut.toNat := by
  induction hist with
  | initial => exact ⟨[], SplitModel.initial_model 24, rfl, fun _ => rfl⟩
  | newSlot _ ih =>
    obtain ⟨entries, model, empty, prefixEq⟩ := ih
    refine ⟨entries, model, empty, fun cut => ?_⟩
    rw [prefixEq]
    simp [rowSum, slotRead, DeadlineRow.slot, contribution]
  | rollback _ _ ih => exact ih
  | @write s next root out left right old fresh freeze _ runs ih =>
    obtain ⟨before, model, empty, opening⟩ := ih
    obtain ⟨after, valid, frame, _⟩ := runs.accumulates empty model
    have sentinel : (next.nodes 0).amounts = zero := by rwa [frame.rows 0 (Nat.zero_le _)]
    refine ⟨after, valid, sentinel, fun cut => ?_⟩
    have start (c : Key) := (opening c).trans (row_at left right old c.toNat)
    have read := live_writer_read old.key fresh.key old.units fresh.units freeze
      (rowSum (left ++ right)) runs empty model start cut
    rw [valid.pinned sentinel] at read
    have eq := Option.some.inj read
    cases freeze <;> simpa [DeadlineRow.slot, row_at] using eq

theorem writer_history_prefix {s root rows} (hist : WriterHistory s root rows) (cut : Key) :
    (pinnedPrefix s cut 25 root).map Amounts.units = some (rowSum rows cut.toNat) := by
  obtain ⟨entries, model, empty, reads⟩ := writer_history_model hist
  simp [model.pinned empty, reads]

/-- Editing pending schedules after a saved cutoff preserves its physical
prefix even when the update allocates a different root. -/
theorem pending_edit_preserves_cut {s root next out left right} (old fresh : DeadlineRow)
    (freeze : Bool) (cut : Key)
    (hist : WriterHistory s root (left ++ old :: right))
    (run : Inv42.Runs (writerUpdates old.key fresh.key old.units fresh.units false freeze)
      s root next out)
    (oldPending : old.key = 0 ∨ cut < old.key)
    (newPending : freeze = true ∨ fresh.key = 0 ∨ cut < fresh.key) :
    (pinnedPrefix next cut 25 out).map Amounts.units =
      (pinnedPrefix s cut 25 root).map Amounts.units := by
  have excluded (q : DeadlineRow) (h : q.key = 0 ∨ cut < q.key) :
      slotRead q.slot cut.toNat = 0 := by
    rcases h with z | later
    · simp [slotRead, DeadlineRow.slot, contribution, z]
    · have lt := BitVec.lt_def.mp later
      simp [slotRead, DeadlineRow.slot, contribution, Nat.not_le_of_lt lt]
  rw [writer_history_prefix (.write old fresh freeze hist run), writer_history_prefix hist]
  cases freeze <;> simp_all [row_at]

def classify (prior : Key) (q : DeadlineRow) : IndexRow :=
  if q.key ≠ 0 ∧ q.key ≤ prior then .counted q.units else .live q.slot

private theorem cutoff_sums (rows : List DeadlineRow) (prior cut : Key)
    (forward : prior ≤ cut) (minimum : Nat) (active : minimum ≤ cut.toNat) :
    rowSum rows prior.toNat = ((rows.map (classify prior)).map openingWord).sum ∧
    rowSum rows cut.toNat = ((rows.map (classify prior)).map (closingWord (cut.toNat+1) minimum)).sum := by
  have perRow (q : DeadlineRow) :
      slotRead q.slot prior.toNat = openingWord (classify prior q) ∧
      slotRead q.slot cut.toNat = closingWord (cut.toNat+1) minimum (classify prior q) := by
    have le := BitVec.le_def.mp forward
    by_cases zeroKey : q.key = 0#48
    · simp [classify, zeroKey, openingWord, closingWord, released, due, DeadlineRow.slot, slotRead, contribution]
    · have nz : q.key.toNat ≠ 0 := fun h => zeroKey (BitVec.eq_of_toNat_eq h)
      have guard : minimum < cut.toNat + 1 := by omega
      by_cases was : q.key ≤ prior
      · have early := BitVec.le_def.mp was
        have still : q.key.toNat ≤ cut.toNat := by omega
        simp [classify, zeroKey, was, openingWord, closingWord, DeadlineRow.slot,
          slotRead, contribution, nz, early, still]
      · have late : ¬ q.key.toNat ≤ prior.toNat := fun h => was (BitVec.le_def.mpr h)
        by_cases hit : q.key.toNat ≤ cut.toNat <;>
          simp [classify, was, openingWord, closingWord, released, due, DeadlineRow.slot,
            slotRead, contribution, nz, late, guard, Nat.lt_succ_iff, hit]
  induction rows with
  | nil => exact ⟨rfl, rfl⟩
  | cons q tail ih =>
    exact ⟨congrArg₂ (· + ·) (perRow q).1 ih.1, congrArg₂ (· + ·) (perRow q).2 ih.2⟩

theorem batch_from_history {s root rows} (hist : WriterHistory s root rows)
    (prior cut : Key) (forward : prior ≤ cut) (minimum total : Nat) (active : minimum ≤ cut.toNat)
    (saved : Word) (savedRead : (pinnedPrefix s prior 25 root).map Amounts.units = some saved)
    (book : OperandCaps.BookHistory total (((rows.map (classify prior)).filterMap liveSlot).map Slot.units)) :
    ∃ word, (pinnedPrefix s cut 25 root).map Amounts.units = some word ∧
      OperandCaps.BookHistory (total - (word - saved).toNat)
        (((rows.map (classify prior)).filterMap liveSlot).map (remaining · (cut.toNat+1) minimum)) := by
  rw [writer_history_prefix hist] at savedRead
  obtain ⟨first, last⟩ := cutoff_sums rows prior cut forward minimum active
  exact ⟨_, writer_history_prefix hist cut, indexed_history _ _ _ _ _ _ book
    ((Option.some.inj savedRead).symm.trans first) last⟩

#print axioms batch_from_history
#print axioms pending_edit_preserves_cut
#print axioms writer_history_model
#print axioms writer_history_prefix

end Inv03.FinalityCheckpoint
