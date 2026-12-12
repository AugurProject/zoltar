import FullChoice

namespace Inv12.BranchCount
open CashAllocation Inv12.FullChoice

/-- Count a branch once, retaining the last occurrence in the list. -/
def distinctValues : List Nat → List Nat
  | [] => []
  | x :: xs =>
    let tail := distinctValues xs
    if x ∈ tail then tail else x :: tail

private theorem membership (k : Nat) (xs : List Nat) : k ∈ distinctValues xs ↔ k ∈ xs := by
  induction xs generalizing k with
  | nil => simp [distinctValues]
  | cons x xs ih =>
    simp only [distinctValues]
    split
    · rename_i prior
      have present := (ih x).mp prior
      simp only [List.mem_cons, ih k]
      constructor
      · exact Or.inr
      · rintro (rfl | h)
        · exact present
        · exact h
    · simp [ih]

private theorem properties (xs : List Nat) :
    (distinctValues xs).Nodup ∧ (distinctValues xs).length ≤ xs.length := by
  induction xs with
  | nil => simp [distinctValues]
  | cons x xs ih =>
    simp only [distinctValues]
    split
    · exact ⟨ih.1, by simp; omega⟩
    · rename_i fresh
      exact ⟨List.nodup_cons.mpr ⟨fresh, ih.1⟩, Nat.succ_le_succ ih.2⟩

def outcomes (source : Source) (es : List Export) : List Outcome :=
  distinctValues ((sourceExports source es).map Export.outcome)

def keys (route : Route) (source : Source) (es : List Export) : List Child :=
  distinctValues ((outcomes source es).map (route source))

theorem key_witness {route source es k} : k ∈ keys route source es ↔
    ∃ e ∈ es, e.source = source ∧ route source e.outcome = k := by
  simp only [keys, membership, List.mem_map, outcomes, sourceExports, List.mem_filter,
    beq_iff_eq]
  constructor
  · rintro ⟨o, ⟨e, ⟨mem, own⟩, rfl⟩, key⟩
    exact ⟨e, mem, own, key⟩
  · rintro ⟨e, mem, own, key⟩
    exact ⟨e.outcome, ⟨e, ⟨mem, own⟩, rfl⟩, key⟩

/-- Only writers from other sources can invalidate attribution. Different
outcomes of this source may have the same key. -/
def compatible (route : Route) (source : Source) (es : List Export) : Bool :=
  let owned := keys route source es
  es.all fun e => e.source == source || !owned.contains (route e.source e.outcome)

private theorem routing {route source es} (ok : compatible route source es = true) :
    Routed route source (keys route source es) es := by
  intro e mem
  constructor
  · intro atKey
    have row := List.all_eq_true.mp ok e mem
    simpa [atKey] using row
  · intro own
    exact key_witness.mpr ⟨e, mem, own, by rw [own]⟩

private theorem exports_positive {route s t es} (run : Execution route s t es) :
    ∀ e ∈ es, 0 < e.commitment := by
  induction run with
  | empty | rollback => simp
  | seq _ _ a b =>
    intro e mem
    exact (List.mem_append.mp mem).elim (a e) (b e)
  | step step =>
    cases step with
    | frame | freeze => simp
    | choose _ _ _ _ _ pos => simpa using pos

private theorem positive_weight {es : List Export} {e : Export}
    (mem : e ∈ es) (positive : 0 < e.commitment) : 0 < weight es := by
  induction es with
  | nil => contradiction
  | cons h t ih =>
    simp only [weight, List.map_cons, List.sum_cons]
    rcases List.mem_cons.mp mem with rfl | inTail
    · omega
    · have := ih inTail
      unfold weight at this
      omega

theorem computed_rows {route s es source} (run : Frames route deployed s es) :
    ∀ k ∈ keys route source es, 0 < (s.allocation.branches k).chosen := by
  have trace := project run
  have counts := (fromDeployment trace).2.1
  intro k mem
  obtain ⟨e, occurs, own, atKey⟩ := key_witness.mp mem
  rw [counts]
  exact positive_weight (e := e) (List.mem_filter.mpr ⟨occurs, by simpa [own] using atKey⟩)
    (exports_positive trace e occurs)

theorem assigned_bound {route s es source f} (run : Frames route deployed s es)
    (frozen : s.allocation.frozen source = some f)
    (covered : FullCoverage source f es) (nonempty : 0 < (outcomes source es).length)
    (ok : compatible route source es = true) :
    s.assigned source ≤ f.cash ∧
    f.cash - s.assigned source ≤ (keys route source es).length - 1 ∧
    f.cash - s.assigned source ≤ (outcomes source es).length - 1 := by
  have props := properties ((outcomes source es).map (route source))
  have small : (keys route source es).length ≤ (outcomes source es).length := by simpa [keys] using props.2
  have pos : 0 < (keys route source es).length := by
    cases h : outcomes source es with
    | nil => simp [h] at nonempty
    | cons o rest =>
      have m : route source o ∈ keys route source es := by
        simp [keys, membership, h]
      exact List.length_pos_of_mem m
  obtain ⟨fits, strong, _⟩ :=
    fullChoiceBound run frozen props.1 (routing ok) pos (computed_rows run) covered
  exact ⟨fits, strong, Nat.le_trans strong (Nat.sub_le_sub_right small 1)⟩

theorem recovery_bound {route s es source f} (run : Frames route deployed s es)
    (frozen : s.allocation.frozen source = some f) (first : s.neutral source = none)
    (covered : FullCoverage source f es) (nonempty : 0 < (outcomes source es).length)
    (ok : compatible route source es = true) :
    Frames route deployed (fund s source f) es ∧
    ∃ n, (fund s source f).neutral source = some n ∧ n = f.cash - s.assigned source ∧
      n ≤ (keys route source es).length - 1 ∧ n ≤ (outcomes source es).length - 1 := by
  obtain ⟨fits, keyed, byOutcome⟩ := assigned_bound run frozen covered nonempty ok
  have funded : Frames route deployed (fund s source f) (es ++ []) :=
    .group run (.cut (.firstFund s source f frozen first fits))
  exact ⟨by simpa using funded, _, by simp [fund, CashAllocation.set], rfl, keyed, byOutcome⟩

theorem single_source {route source es} (only : ∀ e ∈ es, e.source = source) :
    compatible route source es = true := by
  apply List.all_eq_true.mpr
  intro e mem
  simp [only e mem]

private def a : Export := ⟨1, 10, 4, 3⟩
private def b : Export := ⟨1, 11, 4, 5⟩
private def c : Export := ⟨1, 12, 8, 2⟩
private def foreign : Export := ⟨2, 10, 4, 1⟩

-- Counting by outcome also bounds dust when several outcomes name one row.
example : outcomes 1 [a, b, c] = [4, 8] ∧ keys (fun _ _ => 9) 1 [a, b, c] = [9] ∧
    compatible (fun _ _ => 9) 1 [a, b, c] = true := by decide

private def exampleRoute (source outcome : Nat) := source * 100 + outcome

private def freezeAt (s : Ledger) (source : Source) (cash commitment : Nat) : Ledger :=
  {s with allocation := freeze s.allocation source ⟨cash, commitment, 0, 0⟩}

private theorem chooseAt (s : Ledger) (e : Export) (f : Snapshot)
    (snap : s.allocation.frozen e.source = some f)
    (fresh : s.allocation.recorded (e.source, e.owner) = false)
    (denom : 0 < f.commitment) (positive : 0 < e.commitment)
    (fits : (s.allocation.branches (exampleRoute e.source e.outcome)).cash ≤
      ((writeChoice exampleRoute s.allocation e f).branches (exampleRoute e.source e.outcome)).cash) :
    Frames exampleRoute s (assignChoice exampleRoute s e f) [e] :=
  .cut (.choose _ _ _ (.choose _ _ _ snap fresh denom positive) fits)

/-- Two source choices share outcome 4, a foreign source also chooses 4 under
a different key, and the final outcome 8 receives the last two units. -/
theorem example_recovery :
    ∃ closing, Frames exampleRoute deployed closing [a, foreign, b, c] ∧
      closing.neutral 1 = some 1 ∧ (outcomes 1 [a, foreign, b, c]).length = 2 ∧
      closing.assigned 1 = 16 := by
  let f : Snapshot := ⟨17, 10⟩
  let g : Snapshot := ⟨11, 1⟩
  let initial := freezeAt deployed 1 17 10
  let opening := freezeAt initial 2 11 1
  let first := assignChoice exampleRoute opening a f
  let mixed := assignChoice exampleRoute first foreign g
  let repeated := assignChoice exampleRoute mixed b f
  let last := assignChoice exampleRoute repeated c f
  have init : Frames exampleRoute deployed initial [] := .cut (.freeze ..)
  have both : Frames exampleRoute initial opening [] := .cut (.freeze ..)
  have chooseA := chooseAt opening a f rfl rfl (by decide) (by decide) (by decide)
  have chooseForeign := chooseAt first foreign g rfl rfl (by decide) (by decide) (by decide)
  have chooseB := chooseAt mixed b f rfl rfl (by decide) (by decide) (by decide)
  have chooseC := chooseAt repeated c f rfl rfl (by decide) (by decide) (by decide)
  have run : Frames exampleRoute deployed last [a, foreign, b, c] :=
    (((((init.group both).group chooseA).group chooseForeign).group chooseB).group chooseC)
  obtain ⟨funded, n, read, amount, _, _⟩ := recovery_bound (source := 1) (f := f)
    run rfl rfl (by unfold FullCoverage; decide) (by decide) (by decide)
  have exactAmount : f.cash - last.assigned 1 = 1 := by decide
  exact ⟨_, funded, read.trans (congrArg some (amount.trans exactAmount)), by decide, by decide⟩

theorem assigned_after_last_choice {route s t es source}
    (suffix : Frames route s t es) (finished : ∀ e ∈ es, e.source ≠ source) :
    t.assigned source = s.assigned source := by
  induction suffix with
  | rollback => rfl
  | group _ _ left right =>
    exact (right (fun e mem => finished e (List.mem_append_right _ mem))).trans
      (left (fun e mem => finished e (List.mem_append_left _ mem)))
  | cut effect =>
    cases effect with
    | frame | freeze | firstFund => rfl
    | choose e _ _ _ =>
      have h := finished e (by simp)
      simp [assignChoice, CashAllocation.set, Ne.symm h]

theorem funding_after_last_choice {route s t es later source f}
    (history : Frames route deployed s es) (suffix : Frames route s t later)
    (finished : ∀ e ∈ later, e.source ≠ source)
    (frozen : s.allocation.frozen source = some f)
    (first : t.neutral source = none)
    (covered : FullCoverage source f es) (nonempty : 0 < (outcomes source es).length)
    (ok : compatible route source es = true) :
    Frames route deployed (fund t source f) (es ++ later) ∧
    ∃ n, (fund t source f).neutral source = some n ∧ n = f.cash - s.assigned source ∧
      n ≤ (outcomes source es).length - 1 := by
  have kept := assigned_after_last_choice suffix finished
  have atFunding := frozenPersists (project suffix) frozen
  obtain ⟨fits, _, bound⟩ := assigned_bound history frozen covered nonempty ok
  have funded : Frames route t (fund t source f) [] :=
    .cut (.firstFund t source f atFunding first (kept ▸ fits))
  exact ⟨by simpa using Frames.group (Frames.group history suffix) funded,
    f.cash - s.assigned source, by simp [fund, CashAllocation.set, kept], rfl, bound⟩

end Inv12.BranchCount

#print axioms Inv12.BranchCount.key_witness
#print axioms Inv12.BranchCount.computed_rows
#print axioms Inv12.BranchCount.assigned_bound
#print axioms Inv12.BranchCount.recovery_bound
#print axioms Inv12.BranchCount.single_source
#print axioms Inv12.BranchCount.example_recovery
#print axioms Inv12.BranchCount.assigned_after_last_choice
#print axioms Inv12.BranchCount.funding_after_last_choice
