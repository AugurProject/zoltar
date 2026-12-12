import Portfolio.Model

namespace Inv67.Cohort

open Portfolio

abbrev Key := BitVec 48
abbrev Word := BitVec 256

structure Row where
  question : Question
  deadline : Key
  explicitFrozen : Bool

-- A pooled freeze keeps the original indexed snapshot below the cutoff.
def Row.indexed (r : Row) : Bool :=
  !r.explicitFrozen && decide (r.deadline ≠ 0)

def Row.through (cutoff : Key) (r : Row) : Bool :=
  r.indexed && decide (r.deadline ≤ cutoff)

def Row.mature (previous cutoff : Key) (r : Row) : Bool :=
  r.through cutoff && decide (previous < r.deadline)

def weight (rows : List Row) (p : Row → Bool) : Nat :=
  units ((rows.filter p).map Row.question)

def Row.word (r : Row) (cutoff : Key) : Word :=
  BitVec.ofNat 256 (weight [r] (Row.through cutoff))

structure State where
  rows : List Row
  read : Key → Word
  saved : Word
  cutoff : Key

structure State.Accounted (s : State) : Prop where
  distinct : (s.rows.map fun r => r.question.id).Nodup
  read : ∀ key, s.read key = BitVec.ofNat 256 (weight s.rows (Row.through key))
  saved : s.saved = s.read s.cutoff

inductive Step : State → State → Prop where
  | write (left right : List Row) (old new : Row) (s : State) (read : Key → Word)
      (row : s.rows = left ++ old :: right)
      (sameId : new.question.id = old.question.id)
      (live : old.explicitFrozen = false)
      (oldPending : old.deadline = 0 ∨ s.cutoff < old.deadline)
      (newPending : new.explicitFrozen = true ∨ new.deadline = 0 ∨ s.cutoff < new.deadline)
      (readback : ∀ key, read key = s.read key - old.word key + new.word key) :
      Step s { s with rows := left ++ new :: right, read := read }
  | freeze (s : State) (cutoff : Key)
      (forward : s.cutoff ≤ cutoff) :
      Step s { s with
        saved := s.read cutoff
        cutoff := if s.read cutoff = s.saved then s.cutoff else cutoff }

-- An opening with only unscheduled positions and an empty index.
inductive Run : State → Prop where
  | opening (rows : List Row)
      (distinct : (rows.map fun r => r.question.id).Nodup)
      (unscheduled : ∀ r ∈ rows, r.deadline = 0) :
      Run ⟨rows, fun _ => 0, 0, 0⟩
  | snoc : Run s → Step s t → Run t

private theorem weight_append (left right : List Row) (p : Row → Bool) :
    weight (left ++ right) p = weight left p + weight right p := by
  simp [weight, units]

private theorem weight_split (left right : List Row) (r : Row) (key : Key) :
    BitVec.ofNat 256 (weight (left ++ r :: right) (Row.through key)) =
      (BitVec.ofNat 256 (weight left (Row.through key)) +
        BitVec.ofNat 256 (weight right (Row.through key))) + r.word key := by
  rw [show left ++ r :: right = left ++ [r] ++ right by simp]
  simp only [weight_append, BitVec.ofNat_add, Row.word]
  ac_rfl

private theorem row_word_zero (r : Row) (key : Key)
    (excluded : r.explicitFrozen = true ∨ r.deadline = 0 ∨ key < r.deadline) :
    r.word key = 0 := by
  rcases excluded with explicit | unscheduled | late
  · simp [Row.word, weight, units, Row.through, Row.indexed, explicit]
  · simp [Row.word, weight, units, Row.through, Row.indexed, unscheduled]
  · simp [Row.word, weight, units, Row.through, BitVec.not_le.mpr late]

theorem Step.accounted (step : Step s t) (valid : s.Accounted) : t.Accounted := by
  cases step with
  | write left right old new s read row sameId _ oldPending newPending readback =>
    refine ⟨?_, ?_, ?_⟩
    · have distinct := valid.distinct
      rw [row] at distinct
      simpa [List.map_append, sameId] using distinct
    · intro key
      change read key = _
      rw [readback, valid.read, row, weight_split, BitVec.add_sub_cancel, weight_split]
    · change s.saved = read s.cutoff
      rw [readback, row_word_zero old s.cutoff (Or.inr oldPending),
        row_word_zero new s.cutoff newPending]
      simpa using valid.saved
  | freeze s cutoff _ =>
    refine ⟨valid.distinct, valid.read, ?_⟩
    change s.read cutoff =
      s.read (if s.read cutoff = s.saved then s.cutoff else cutoff)
    split
    · rename_i unchanged
      exact unchanged.trans valid.saved
    · rfl

theorem Run.accounted (run : Run s) : s.Accounted := by
  induction run with
  | opening rows distinct unscheduled =>
    refine ⟨distinct, fun key => ?_, rfl⟩
    have empty : rows.filter (Row.through key) = [] := by
      apply List.filter_eq_nil_iff.mpr
      intro r mem
      simp [Row.through, Row.indexed, unscheduled r mem]
    simp [weight, units, empty]
  | snoc _ step ih => exact step.accounted ih

private theorem weight_interval (rows : List Row) (ordered : previous ≤ cutoff) :
    weight rows (Row.through cutoff) =
      weight rows (Row.mature previous cutoff) + weight rows (Row.through previous) := by
  induction rows with
  | nil => rfl
  | cons r rows ih =>
    simp only [show r :: rows = [r] ++ rows by rfl, weight_append, ih]
    by_cases earlier : r.deadline ≤ previous
    · have included := BitVec.le_trans earlier ordered
      have same : r.through cutoff = r.through previous := by
        simp [Row.through, included, earlier]
      have absent : r.mature previous cutoff = false := by
        simp [Row.mature, BitVec.not_lt.mpr earlier]
      simp only [weight, List.filter_cons, same, absent, Bool.false_eq_true,
        ↓reduceIte, List.filter_nil, List.map_nil, units, List.sum_nil]
      omega
    · have absent : r.through previous = false := by simp [Row.through, earlier]
      have same : r.mature previous cutoff = r.through cutoff := by
        simp [Row.mature, BitVec.not_le.mp earlier]
      simp only [weight, List.filter_cons, same, absent, Bool.false_eq_true,
        ↓reduceIte, List.filter_nil, List.map_nil, units, List.sum_nil]
      omega

theorem Run.prefix_delta (run : Run s) (forward : s.cutoff ≤ cutoff)
    (fits : weight s.rows (Row.mature s.cutoff cutoff) < 2^256) :
    (s.read cutoff - s.saved).toNat = weight s.rows (Row.mature s.cutoff cutoff) := by
  have valid := run.accounted
  rw [valid.saved, valid.read cutoff, valid.read s.cutoff,
    weight_interval s.rows forward, BitVec.ofNat_add, BitVec.add_sub_cancel,
    BitVec.toNat_ofNat, Nat.mod_eq_of_lt fits]

theorem Run.cohort_distinct (run : Run s) :
    ((s.rows.filter (Row.mature s.cutoff cutoff)).map fun r => r.question.id).Nodup :=
  (List.filter_sublist.map _).nodup run.accounted.distinct

#print axioms Run.cohort_distinct
#print axioms Run.accounted
#print axioms Run.prefix_delta

end Inv67.Cohort
