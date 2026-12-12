import Suffix

namespace Inv10.TreeClock.CohortClock
open CommittedClaim Comparison

-- _touch can push tags without relinking, for example when claiming fees.
inductive Push : Tree → Tree → Prop where
  | root : Push (.branch stamp left right) (.branch 0 (tagged stamp left) (tagged stamp right))
  | left : Push left next → Push (.branch stamp left right) (.branch stamp next right)
  | right : Push right next → Push (.branch stamp left right) (.branch stamp left next)

theorem push_rows {tree next : Tree} (step : Push tree next) (carry : Nat) :
    rows carry next = rows carry tree := by
  induction step generalizing carry with
  | root => simp [rows, rows_tagged]
  | left _ ih => simp [rows, ih]
  | right _ ih => simp [rows, ih]

theorem write_other_row {tree : Tree} {carry id epoch : Nat} {row : Row}
    (mem : row ∈ rows carry tree) (distinct : row.1.id ≠ id) :
    row ∈ rows carry (writeEpoch id epoch tree) := by
  induction tree generalizing carry with
  | leaf key stamp =>
    simp [rows] at mem
    subst row
    simp [rows, writeEpoch, distinct]
  | branch stamp left right il ir =>
    simp only [rows, writeEpoch, List.mem_append] at mem ⊢
    exact mem.elim (fun h => Or.inl (il h)) (fun h => Or.inr (ir h))

-- Project edits to batch zero. An edit outside this root is a stutter.
-- A prior partial claim can detach/reinsert the cohort at the same key.
inductive Edit (cohort : Key) : Tree → Tree → Prop where
  | stutter : Edit cohort tree tree
  | push : Push tree next → Edit cohort tree next
  | insert {row : Row} : row.1.id ≠ cohort.id → Edit cohort tree (insert row (some tree))
  | write {id : Nat} : id ≠ cohort.id → Edit cohort tree (writeEpoch id epoch tree)
  | other {taken : Row} :
      remove 0 path tree = some (taken, rest) →
      taken.1.id ≠ cohort.id →
      putBack taken price keep rest = some next →
      Edit cohort tree next
  | partialClaim :
      remove 0 path tree = some (taken, rest) →
      taken.1 = cohort →
      Edit cohort tree (insert taken rest)

theorem edit_row {cohort : Key} {tree next : Tree} {epoch : Nat}
    (edit : Edit cohort tree next) (mem : (cohort, epoch) ∈ rows 0 tree) :
    (cohort, epoch) ∈ rows 0 next := by
  cases edit with
  | stutter => exact mem
  | push h => rwa [push_rows h]
  | insert => exact (mem_insert _ _ _).mpr (Or.inr mem)
  | write h => exact write_other_row mem (Ne.symm h)
  | @other path tree rest price keep next taken take different put =>
    have preserved := survivor _ _ _ (cohort, epoch) _ price keep take (Ne.symm different)
    rw [put] at preserved
    exact preserved.mpr mem
  | partialClaim take _ => exact (mem_insert _ _ _).mpr ((mem_remove _ _ _ _ _ _ take).mp mem)

-- Imported cohort starts with raw and mutation epochs zero. Other imports
-- and tree operations before seal may be projected as the same edits.
inductive Imports (key : Key) : Tree → Prop where
  | install (root : Option Tree) : Imports key (insert (key, 0) root)
  | edit : Imports key tree → Edit key tree next → Imports key next

theorem import_row {key : Key} {tree : Tree} (imported : Imports key tree) :
    (key, 0) ∈ rows 0 tree := by
  induction imported with
  | install => exact (mem_insert _ _ _).mpr (Or.inl rfl)
  | edit _ step prior => exact edit_row step prior

def sealRoot (price time deadline : Nat) (tree : Tree) : Tree :=
  if time < deadline then suffix price 1 tree else tree

theorem seal_row {key : Key} {tree : Tree} (imported : Imports key tree)
    (ordered : PriceOrdered tree) (price time deadline : Nat) :
    (key, (observe (sealReport price time deadline) (initialClock emptyReport) key.price).observed)
      ∈ rows 0 (sealRoot price time deadline tree) := by
  by_cases valid : time < deadline
  · by_cases healthy : price ≤ key.price <;>
      simpa [sealRoot, sealReport, valid, observe, record, emptyReport, recovered, initialClock, healthy] using
      suffix_row (price := price) (epoch := 1) ordered (import_row imported) (by simp)
  · simpa [sealRoot, sealReport, valid, observe, emptyReport, recovered, initialClock] using
      import_row imported

theorem seal_bound (price time deadline threshold : Nat) :
    (observe (sealReport price time deadline) (initialClock emptyReport) threshold).observed ≤
      (sealReport price time deadline).epoch := by
  simp [observe, recovered, initialClock, emptyReport]
  split <;> simp

-- The quote list is the actual sequence of operating acceptances in this
-- projection. Edits share the tree before and after each acceptance.
inductive Steps (key : Key) : Report → Tree → List Quote → Report → Tree → Prop where
  | done : Steps key report tree [] report tree
  | edit : Edit key tree next → Steps key report next quotes final root →
      Steps key report tree quotes final root
  | accept (q : Quote) : PriceOrdered tree →
      Steps key (accepted report q)
        (suffix q.price (accepted report q).epoch tree) quotes final root →
      Steps key report tree (q :: quotes) final root

theorem replay_rows {key : Key} {report final : Report} {tree root : Tree} {quotes : List Quote}
    (steps : Steps key report tree quotes final root) (clock : Clock) (last : Nat)
    (mem : (key, clock.observed) ∈ rows 0 tree) (bounded : clock.observed ≤ report.epoch) :
    let (r, c, _) := cohortReports key.price quotes report clock last
    final = r ∧ (key, c.observed) ∈ rows 0 root := by
  induction steps generalizing clock last with
  | done => exact ⟨rfl, mem⟩
  | edit step _ ih => exact ih clock last (edit_row step mem) bounded
  | @accept tree report quotes final root q order _ ih =>
    let next := accepted report q
    let updated := observe next clock key.price
    have ep : next.epoch = report.epoch + 1 := rfl
    have price : next.price = q.price := rfl
    have priorBound : clock.observed ≤ next.epoch := by omega
    have stamp : updated.observed = if q.price ≤ key.price then next.epoch else clock.observed := by
      by_cases good : q.price ≤ key.price <;> simp [updated, observe, recovered, price, good]
    have newMem : (key, updated.observed) ∈ rows 0 (suffix q.price next.epoch tree) := by
      rw [stamp]
      exact suffix_row (price := q.price) order mem priorBound
    have newBound : updated.observed ≤ next.epoch := by
      rw [stamp]
      split
      · exact Nat.le_refl _
      · exact priorBound
    exact ih updated q.time newMem newBound

theorem canonical_rows {key : Key} {tree root : Tree} {report : Report} {quotes : List Quote}
    {price time deadline : Nat} (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price time deadline) (sealRoot price time deadline tree)
      quotes report root) :
    let (r, c, _) := canonicalCohort key.price price time deadline quotes
    report = r ∧ (key, c.observed) ∈ rows 0 root :=
  replay_rows steps _ time (seal_row imported ordered price time deadline)
    (seal_bound price time deadline key.price)

theorem observe_fields (report : Report) (clock : Clock) (threshold stamp : Nat) :
    { observe report clock threshold with observed := stamp } = { clock with observed := stamp } := by
  unfold observe recovered
  split <;> rfl

theorem cohort_reports_fields (threshold : Nat) (quotes : List Quote) (report : Report)
    (clock : Clock) (last : Nat) :
    let c := (cohortReports threshold quotes report clock last).2.1
    c = { clock with observed := c.observed } := by
  induction quotes generalizing report clock last with
  | nil => cases clock; rfl
  | cons q qs ih =>
    rw [cohortReports]
    exact (ih (accepted report q) (observe (accepted report q) clock threshold) q.time).trans
      (observe_fields _ _ _ _)

theorem canonical_mutation (threshold price time deadline : Nat) (quotes : List Quote) :
    let c := (canonicalCohort threshold price time deadline quotes).2.1
    c = { initialClock emptyReport with observed := c.observed } := by
  unfold canonicalCohort
  exact (cohort_reports_fields _ _ _ _ _).trans (observe_fields _ _ _ _)

-- The view walks parents; the recursive representation accumulates the same
-- maximum in the opposite direction. Touch materializes it before detach.
def readPath (carry : Nat) (path : List Bool) (tree : Tree) : Option Row :=
  match path, tree with
  | [], .leaf key raw => some (key, max carry raw)
  | false :: tail, .branch stamp left _ => readPath (max carry stamp) tail left
  | true :: tail, .branch stamp _ right => readPath (max carry stamp) tail right
  | _, _ => none

theorem detach_read {tree : Tree} {carry : Nat} {path : List Bool}
    {taken : Row} {rest : Option Tree}
    (take : remove carry path tree = some (taken, rest)) :
    readPath carry path tree = some taken := by
  induction path generalizing carry tree rest taken with
  | nil => cases tree <;> simp [remove, readPath] at take ⊢; exact take.1
  | cons dir path ih =>
    cases tree with
    | leaf => simp [remove] at take
    | branch stamp left right =>
      cases dir
      · cases step : remove (max carry stamp) path left with
        | none => simp [remove, step] at take
        | some result =>
          obtain ⟨row, next⟩ := result
          simp [remove, step] at take
          simpa [readPath, take.1] using ih step
      · cases step : remove (max carry stamp) path right with
        | none => simp [remove, step] at take
        | some result =>
          obtain ⟨row, next⟩ := result
          simp [remove, step] at take
          simpa [readPath, take.1] using ih step

theorem detach_correspondence {key : Key} {tree root : Tree} {report : Report}
    {quotes : List Quote} {price time deadline : Nat} {path : List Bool}
    {taken : Row} {rest : Option Tree}
    (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price time deadline) (sealRoot price time deadline tree)
      quotes report root)
    (unique : UniqueRows root) (take : remove 0 path root = some (taken, rest))
    (identity : taken.1.id = key.id) :
    let (r, c, _) := canonicalCohort key.price price time deadline quotes
    report = r ∧ taken.1 = key ∧ { initialClock emptyReport with observed := taken.2 } = c := by
  have represented := canonical_rows imported ordered steps
  have slots := canonical_mutation key.price price time deadline quotes
  generalize canon : canonicalCohort key.price price time deadline quotes = result at represented slots ⊢
  obtain ⟨r, c, t⟩ := result
  obtain ⟨reportEq, rowMem⟩ := represented
  have takenMem := (mem_remove _ _ _ taken taken _ take).mpr (Or.inl rfl)
  have read := unique taken (key, c.observed) takenMem rowMem identity
  rw [read]
  exact ⟨reportEq, rfl, slots.symm⟩

#print axioms push_rows
#print axioms write_other_row
#print axioms edit_row
#print axioms import_row
#print axioms seal_row
#print axioms seal_bound
#print axioms replay_rows
#print axioms canonical_rows
#print axioms observe_fields
#print axioms cohort_reports_fields
#print axioms canonical_mutation
#print axioms detach_read
#print axioms detach_correspondence

end Inv10.TreeClock.CohortClock
