import Inv42
import Cohort.History

namespace Inv67.Cohort

open MaturityLeaf MaturityMismatch MaturityPath MaturityPersistence RetainedRebuild SameModel

def indexRead (store : Store) (root : Id) (key : Cohort.Key) : Cohort.Word :=
  ((pinnedPrefix store key 25 root).getD zero).units

private theorem update_read {s t : Store} {root out : Id} {entries : List Entry}
    {key : Cohort.Key} {delta : Amounts}
    (model : Model s 25 root entries) (empty : (s.nodes 0).amounts = zero)
    (returned : runPublic key delta s root = .returned t out) :
    ∃ entries', Model t 25 out entries' ∧ (t.nodes 0).amounts = zero ∧
      ∀ cutoff, indexRead t out cutoff =
        indexRead s root cutoff + (Inv42.contribution key delta cutoff).units := by
  obtain ⟨entries', next, frame, answers⟩ := Inv42.step returned empty model
  have empty' : (t.nodes 0).amounts = zero := by
    rw [frame.rows 0 (Nat.zero_le _), empty]
  refine ⟨entries', next, empty', fun cutoff => ?_⟩
  simp only [indexRead, model.pinned empty, next.pinned empty', Option.getD_some, answers,
    Amounts.plus]

private def Row.amount (r : Row) : Cohort.Word := BitVec.ofNat 256 r.question.units

/-- The active writer's actual index calls, including the coalesced same-key update. -/
inductive Writer (old new : Row) : Store → Id → Store → Id → Prop where
  | explicit (marked : new.explicitFrozen = true) :
      runPublic old.deadline ⟨-old.amount, 0⟩ s root = .returned t out →
      Writer old new s root t out
  | same (live : new.explicitFrozen = false) (sameKey : new.deadline = old.deadline) :
      runPublic old.deadline ⟨new.amount - old.amount, 0⟩ s root = .returned t out →
      Writer old new s root t out
  | move (live : new.explicitFrozen = false) (changedKey : new.deadline ≠ old.deadline) :
      runPublic old.deadline ⟨-old.amount, 0⟩ s root = .returned mid middle →
      runPublic new.deadline ⟨new.amount, 0⟩ mid middle = .returned t out →
      Writer old new s root t out

private theorem word_as_amount (r : Row) (cutoff : Cohort.Key) :
    r.word cutoff = if r.explicitFrozen = false ∧ r.deadline ≠ 0 ∧ r.deadline ≤ cutoff
      then r.amount else 0 := by
  have included : r.through cutoff = true ↔
      r.explicitFrozen = false ∧ r.deadline ≠ 0 ∧ r.deadline ≤ cutoff := by
    simp [Row.through, Row.indexed, and_assoc]
  by_cases h : r.through cutoff = true
  · rw [ite_eq_left (included.mp h)]
    simp [Row.word, weight, Portfolio.units, Row.amount, h]
  · rw [ite_eq_right (fun present => h (included.mpr present))]
    simp [Row.word, weight, Portfolio.units, h]

private theorem contribution_units (key cutoff : Cohort.Key) (units : Cohort.Word) :
    (Inv42.contribution key ⟨units, 0⟩ cutoff).units =
      if key ≠ 0 ∧ key ≤ cutoff then units else 0 := by
  by_cases absent : key = 0#48
  · simp [Inv42.contribution, absent, zero]
  · by_cases included : key ≤ cutoff <;> simp [Inv42.contribution, absent, effect, included, zero]

theorem Writer.readback (write : Writer old new s root t out) (live : old.explicitFrozen = false)
    (model : Model s 25 root entries) (empty : (s.nodes 0).amounts = zero) :
    ∃ entries', Model t 25 out entries' ∧ (t.nodes 0).amounts = zero ∧
      ∀ cutoff, indexRead t out cutoff =
        indexRead s root cutoff - old.word cutoff + new.word cutoff := by
  cases write with
  | explicit marked returned =>
    obtain ⟨entries', next, empty', effect⟩ := update_read model empty returned
    refine ⟨entries', next, empty', fun cutoff => ?_⟩
    rw [effect, contribution_units, word_as_amount, word_as_amount]
    simp only [live, marked, Bool.true_eq_false, false_and, ite_false, true_and]
    split <;> simp [BitVec.sub_eq_add_neg]
  | same active sameKey returned =>
    obtain ⟨entries', next, empty', effect⟩ := update_read model empty returned
    refine ⟨entries', next, empty', fun cutoff => ?_⟩
    rw [effect, contribution_units, word_as_amount, word_as_amount, sameKey]
    simp only [live, active, true_and]
    split
    · simp [BitVec.sub_eq_add_neg]
      ac_rfl
    · simp
  | move active _ removed inserted =>
    obtain ⟨_, mid, midEmpty, remove⟩ := update_read model empty removed
    obtain ⟨entries', next, empty', insert⟩ := update_read mid midEmpty inserted
    refine ⟨entries', next, empty', fun cutoff => ?_⟩
    rw [insert, remove, contribution_units, contribution_units, word_as_amount, word_as_amount]
    simp only [live, active, true_and]
    split <;> simp [BitVec.sub_eq_add_neg]

theorem Writer.step (write : Writer old new store root next out)
    (model : Model store 25 root entries) (empty : (store.nodes 0).amounts = zero)
    (reads : s.read = indexRead store root) (row : s.rows = left ++ old :: right)
    (sameId : new.question.id = old.question.id) (live : old.explicitFrozen = false)
    (oldPending : old.deadline = 0 ∨ s.cutoff < old.deadline)
    (newPending : new.explicitFrozen = true ∨ new.deadline = 0 ∨ s.cutoff < new.deadline) :
    ∃ entries', Model next 25 out entries' ∧ (next.nodes 0).amounts = zero ∧
      Step s { s with rows := left ++ new :: right, read := indexRead next out } := by
  obtain ⟨entries', modeled, empty', readback⟩ := write.readback live model empty
  exact ⟨entries', modeled, empty',
    .write left right old new s _ row sameId live oldPending newPending (reads.symm ▸ readback)⟩

#print axioms Writer.readback
#print axioms Writer.step

end Inv67.Cohort
