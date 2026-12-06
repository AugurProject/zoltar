import ServiceFrame

namespace Inv09.RequestOwner
open ServiceFrame

/-- Only fields used to address cohort roots. A tree write can replace
its selected root by any word, including zero. -/
structure Cohorts where
  current : Nat
  next : Nat
  saved : Nat
  batch : Nat → Nat
  root : Nat → Nat

inductive BatchOperand where
  | active | current | next | saved | position (id : Nat)

def BatchOperand.read (s : Cohorts) : BatchOperand → Nat
  | .active => 0
  | .current => s.current
  | .next => s.next
  | .saved => s.saved
  | .position id => s.batch id

def Cohorts.currentRoot (s : Cohorts) : Nat := if s.current = 0 then 0 else s.root s.current

/-- Normal return of _promote. A failed checked counter increment reverts
the call and has no committed write. -/
def Cohorts.advance (s : Cohorts) : Cohorts :=
  if s.currentRoot ≠ 0 then s
  else if s.root s.next = 0 then {s with current := 0}
  else {s with current := s.next, next := s.next + 1}

/-- Ordered projection of committed batch selectors and writes. The source
index creates a fresh clone with nextBatch = 1. Capture the source batch
before split reinsertion when filling the new position. -/
inductive CohortHistory : Cohorts → Prop where
  | initialized : CohortHistory ⟨0, 1, 0, fun _ => 0, fun _ => 0⟩
  | initCohorts {s current next} : CohortHistory s → s.next = 1 →
      0 < current → current < next → CohortHistory {s with current, next}
  | assign {s} (id : Nat) (operand : BatchOperand) : CohortHistory s →
      CohortHistory {s with batch := fun i => if i = id then operand.read s else s.batch i}
  | capture {s} (id : Nat) : CohortHistory s → CohortHistory {s with saved := s.batch id}
  | tree {s} (operand : BatchOperand) (value : Nat) : CohortHistory s →
      CohortHistory {s with root := fun k => if k = operand.read s then value else s.root k}
  | promote {s} : CohortHistory s → CohortHistory s.advance

private structure Bounded (s : Cohorts) : Prop where
  positive : 0 < s.next
  current : s.current ≤ s.next
  batch : ∀ i, s.batch i ≤ s.next
  futureEmpty : ∀ k, s.next < k → s.root k = 0
  saved : s.saved ≤ s.next

private theorem operand_bound {s} (h : Bounded s) (operand : BatchOperand) : operand.read s ≤ s.next := by
  cases operand with
  | active => exact Nat.zero_le _
  | current => exact h.current
  | next => exact Nat.le_refl _
  | saved => exact h.saved
  | position i => exact h.batch i

private theorem history_bounded {s : Cohorts} (history : CohortHistory s) : Bounded s := by
  induction history with
  | initialized => exact ⟨by decide, by decide, fun _ => Nat.zero_le _, fun _ _ => rfl, by decide⟩
  | initCohorts old one positive greater ih =>
    obtain ⟨_, _, batch, roots, saved⟩ := ih
    refine ⟨by dsimp; omega, by dsimp; omega, fun i => ?_, fun k hk => roots k (by dsimp at hk; omega), by dsimp; omega⟩
    have := batch i
    dsimp
    omega
  | assign id operand old ih =>
    refine ⟨ih.positive, ih.current, fun i => ?_, ih.futureEmpty, ih.saved⟩
    dsimp
    split
    · exact operand_bound ih operand
    · exact ih.batch i
  | capture id old ih => exact ⟨ih.positive, ih.current, ih.batch, ih.futureEmpty, ih.batch id⟩
  | tree operand value old ih =>
    refine ⟨ih.positive, ih.current, ih.batch, fun k hk => ?_, ih.saved⟩
    have bound := operand_bound ih operand
    dsimp at hk ⊢
    rw [ite_eq_right (by omega)]
    exact ih.futureEmpty k hk
  | promote old ih =>
    obtain ⟨positive, current, batches, roots, saved⟩ := ih
    unfold Cohorts.advance
    split
    · exact ⟨positive, current, batches, roots, saved⟩
    split
    · exact ⟨positive, Nat.zero_le _, batches, roots, saved⟩
    · exact ⟨by dsimp; omega, Nat.le_succ _, fun i => Nat.le_succ_of_le (batches i),
             fun k hk => roots k (by dsimp at hk; omega), by dsimp; omega⟩

def Cohorts.project (s : Cohorts) (tree : Nat → Tree) : Roots :=
  let decode := fun k => if k = 0 then none else some (tree k)
  ⟨decode (s.root 0), decode s.currentRoot, decode (s.root s.next)⟩

theorem promote_project {s : Cohorts} (history : CohortHistory s) (tree : Nat → Tree) :
    s.advance.project tree = promote (s.project tree) := by
  have bounded := history_bounded history
  have nextNonzero := Nat.ne_of_gt bounded.positive
  have fresh := bounded.futureEmpty (s.next + 1) (Nat.lt_succ_self _)
  by_cases current : s.currentRoot = 0
  · by_cases empty : s.root s.next = 0
    · simp [Cohorts.advance, current, empty, Cohorts.project, promote]
      rfl
    · simp [Cohorts.advance, current, empty, Cohorts.project, promote, fresh]
      simp [Cohorts.currentRoot, nextNonzero, empty]
  · simp [Cohorts.advance, current, Cohorts.project, promote]

end Inv09.RequestOwner
