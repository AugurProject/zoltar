import Cohort.History
import PooledRun.Accounting

namespace Inv67.Cohort

open Portfolio PooledRun

def Row.live (previous : Key) (r : Row) : Bool :=
  !r.explicitFrozen && decide (r.deadline = 0 ∨ previous < r.deadline)

structure Projection (s : State) (c : Checkpoint) (b : Book) (cutoff : Key) : Prop where
  questions : b.questions = ((s.rows.filter (Row.live s.cutoff)).map Row.question)
  deadline : ∀ r ∈ s.rows, c.deadline r.question.id = r.deadline.toNat
  explicit : ∀ r ∈ s.rows, c.explicitFrozen r.question.id = 0 ↔ r.explicitFrozen = false
  previous : c.previousCutoff = s.cutoff.toNat
  timestamp : c.timestamp = cutoff.toNat + 1
  maturity : c.maturityPrefix = (s.read cutoff).toNat
  finalized : c.finalizedPrefix = s.saved.toNat

private theorem Projection.selected (p : Projection s c b cutoff) (r : Row) (mem : r ∈ s.rows) :
    c.newlyFrozen r.question ∧ r.live s.cutoff = true ↔ r.mature s.cutoff cutoff = true := by
  simp only [Checkpoint.newlyFrozen, p.explicit r mem, p.deadline r mem, p.previous,
    p.timestamp, Row.live, Row.mature, Row.through, Row.indexed, Bool.and_eq_true,
    decide_eq_true_eq, BitVec.lt_def, BitVec.le_def, Nat.lt_succ_iff]
  have zero : r.deadline = 0 ↔ r.deadline.toNat = 0 := by
    constructor
    · intro h
      rw [h]
      rfl
    · intro h
      exact BitVec.eq_of_toNat_eq h
  simp only [ne_eq, zero]
  cases r.explicitFrozen <;> simp (config := { decide := true }) <;> omega

noncomputable def selectedQuestions (c : Checkpoint) (b : Book) : List Question :=
  open Classical in b.questions.filter fun q => decide (c.newlyFrozen q)

noncomputable def remainingQuestions (c : Checkpoint) (b : Book) : List Question :=
  open Classical in b.questions.filter fun q => !decide (c.newlyFrozen q)

theorem Projection.selects (p : Projection s c b cutoff) (run : Run s)
    (forward : s.cutoff ≤ cutoff) (valid : b.WellFormed) (fits : b.weight < 2^256)
    (clock : c.previousTime ≤ c.timestamp ∧ c.timestamp ≤ c.blockTime)
    (mature : c.minimumFinalAfter < c.timestamp) (positive : 0 < c.reservedUnits) :
    c.Selects b (selectedQuestions c b) (remainingQuestions c b) := by
  classical
  have partition : b.questions.Perm (selectedQuestions c b ++ remainingQuestions c b) := by
    exact (List.filter_append_perm (fun q => decide (c.newlyFrozen q)) b.questions).symm
  have selected : selectedQuestions c b =
      (s.rows.filter (Row.mature s.cutoff cutoff)).map Row.question := by
    unfold selectedQuestions
    rw [p.questions, List.filter_map, List.filter_filter]
    congr 1
    apply List.filter_congr
    intro r mem
    apply Bool.eq_iff_iff.mpr
    simpa using p.selected r mem
  have split : units b.questions = units (selectedQuestions c b) + units (remainingQuestions c b) := by
    have totals := (partition.map Question.units).sum_nat
    simpa [units, List.map_append, List.sum_append_nat] using totals
  have bounded : units b.questions ≤ b.weight := valid.2.2.1
  have cohortFits : weight s.rows (Row.mature s.cutoff cutoff) < 2^256 := by
    have eq : units (selectedQuestions c b) = weight s.rows (Row.mature s.cutoff cutoff) :=
      congrArg units selected
    omega
  refine ⟨clock, ?_, mature, ?_, partition, ?_, ?_, positive⟩
  · have ordered := BitVec.le_def.mp forward
    rw [p.previous, p.timestamp]
    omega
  · rw [p.maturity, p.finalized]
    exact ⟨(s.read cutoff).isLt, s.saved.isLt⟩
  · intro q mem
    simp [selectedQuestions, mem]
  · have delta := run.prefix_delta forward cohortFits
    rw [Checkpoint.reservedUnits, p.maturity, p.finalized,
      Nat.add_sub_assoc (Nat.le_of_lt s.saved.isLt), ← BitVec.toNat_sub', delta, selected]
    rfl

#print axioms Projection.selects

end Inv67.Cohort
