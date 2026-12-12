import GrossShare
import RecoverySource

namespace Inv12.RecoveryBoundary

set_option autoImplicit false

open Inv11.GrossShare (Source OwnerChoice Committed snapshot keyed state cumulative)
open Choices (Child State)

def cash (source : Source) : Nat := (snapshot source.observation).cash
def frozen (source : Source) : Nat := (snapshot source.observation).commitment

-- The journal is for one coordinator and one source. A foreign choice writes
-- the global branch slot, but its assigned-cash write targets a different fork.
inductive Action where
  | choose (choice : OwnerChoice)
  | foreignChoice (key : Child) (backing chosen gross : Nat)
  | frame

structure Entry where
  timestamp : Nat
  action : Action

def choiceAt (entry : Entry) : Option OwnerChoice :=
  match entry.action with
  | .choose choice => some choice
  | _ => none

def choices (journal : List Entry) : List OwnerChoice := journal.filterMap choiceAt

def step (source : Source) (s : State) (entry : Entry) : State :=
  match entry.action with
  | .choose choice => Choices.step (cash source) (frozen source) s (keyed source choice)
  | .foreignChoice key backing chosen gross =>
    { s with backing := Choices.write s.backing key backing
             chosen := Choices.write s.chosen key chosen
             gross := Choices.write s.gross key gross }
  | .frame => s

def Valid (source : Source) (inScope : Child → Prop) (deadline : Nat)
    (entry : Entry) : Prop :=
  match entry.action with
  | .choose choice => SourceGuard.choose entry.timestamp deadline ∧
      inScope (source.childFor choice.outcome)
  | .foreignChoice key .. => ¬ inScope key
  | .frame => True

-- The enumeration is ghost state. Foreign choices never register in it.
structure Aligned (inScope : Child → Prop) (observed projected : State) : Prop where
  assigned : observed.assigned = projected.assigned
  children : observed.children = projected.children
  slots : ∀ key, inScope key → observed.chosen key = projected.chosen key ∧
    observed.backing key = projected.backing key ∧ observed.gross key = projected.gross key

private theorem aligned_choice {source : Source} {inScope : Child → Prop}
    {observed projected : State} (aligned : Aligned inScope observed projected)
    (choice : OwnerChoice) (covered : inScope (source.childFor choice.outcome)) :
    Aligned inScope (Choices.step (cash source) (frozen source) observed (keyed source choice))
      (Choices.step (cash source) (frozen source) projected (keyed source choice)) := by
  obtain ⟨chosen, backing, gross⟩ := aligned.slots _ covered
  refine ⟨?_, ?_, ?_⟩
  · simp [Choices.step, keyed, chosen, gross, aligned.assigned]
  · simp [Choices.step, keyed, chosen, aligned.children] <;> rfl
  · intro key member
    obtain ⟨chosenAt, backingAt, grossAt⟩ := aligned.slots key member
    simp [Choices.step, Choices.write, keyed, chosen, backing, chosenAt, backingAt, grossAt]

private theorem journal_alignment {source : Source} {inScope : Child → Prop} {deadline : Nat}
    (journal : List Entry) {observed projected : State}
    (aligned : Aligned inScope observed projected)
    (valid : ∀ entry ∈ journal, Valid source inScope deadline entry) :
    Aligned inScope (journal.foldl (step source) observed)
      (((choices journal).map (keyed source)).foldl (Choices.step (cash source) (frozen source)) projected) := by
  induction journal generalizing observed projected with
  | nil => exact aligned
  | cons entry rest ih =>
    have head := valid entry (by simp)
    have tail : ∀ item ∈ rest, Valid source inScope deadline item :=
      fun item member => valid item (List.mem_cons_of_mem _ member)
    rcases entry with ⟨timestamp, action⟩
    cases action with
    | choose choice =>
      exact ih (aligned_choice aligned choice head.2) tail
    | foreignChoice key backing chosen gross =>
      apply ih _ tail
      refine ⟨aligned.assigned, aligned.children, ?_⟩
      intro slot member
      have different : slot ≠ key := fun eq => head (eq ▸ member)
      simpa [step, Choices.write, different] using aligned.slots slot member
    | frame => exact ih aligned tail

-- Starts immediately after the first committed freeze, including the case
-- where that freeze is inside the first choose or inside the first recovery.
-- The last journal entry precedes the first successful funding write.
structure Boundary (source : Source) (inScope : Child → Prop) where
  forkTime : Nat
  forkExists : 0 < forkTime
  timestamp : Nat
  recoveryGuard : SourceGuard.recover timestamp (SourceGuard.deadline forkTime)
  initial : State
  clean : Aligned inScope initial Choices.initial
  journal : List Entry
  valid : ∀ entry ∈ journal, Valid source inScope (SourceGuard.deadline forkTime) entry
  uniqueOwners : ((choices journal).map OwnerChoice.owner).Nodup
  positiveExports : ∀ choice ∈ choices journal, 0 < choice.rep ∧ 0 < choice.commitment
  positiveFrozen : choices journal ≠ [] → 0 < frozen source

def beforeFunding {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) : State :=
  boundary.journal.foldl (step source) boundary.initial

def initialNeutral {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) : Nat :=
  neutralCash (cash source) (beforeFunding boundary).assigned

theorem at_cutoff {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) :
    Aligned inScope (beforeFunding boundary) (state source (choices boundary.journal)) :=
  journal_alignment boundary.journal boundary.clean boundary.valid

theorem refreeze_at_recovery {source : Source} (later : Inv11.GrossShare.Seal) :
    Inv11.freeze (some (snapshot source.observation)) later.bookCash later.activeCommitment
      later.currentCommitment later.nextCommitment = snapshot source.observation :=
  Inv11.GrossShare.later_freeze source.observation later

-- Extend the journal with any committed suffix at or after the recovery timestamp.
-- The opposing guards exclude target choices even in the same block.
theorem after_cutoff {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) (suffix : List Entry)
    (valid : ∀ entry ∈ suffix, Valid source inScope (SourceGuard.deadline boundary.forkTime) entry)
    (later : ∀ entry ∈ suffix, boundary.timestamp ≤ entry.timestamp) :
    choices suffix = [] ∧
      Aligned inScope (suffix.foldl (step source) (beforeFunding boundary))
        (state source (choices boundary.journal)) := by
  have empty : choices suffix = [] := by
    apply List.filterMap_eq_nil_iff.mpr
    intro entry member
    have guard := valid entry member
    have time := later entry member
    have recovery := boundary.recoveryGuard
    rcases entry with ⟨timestamp, action⟩
    cases action with
    | choose choice =>
      have early := guard.1
      simp only [SourceGuard.choose] at early
      simp only [SourceGuard.recover] at recovery
      simp only at time
      omega
    | foreignChoice _ _ _ _ => rfl
    | frame => rfl
  refine ⟨empty, ?_⟩
  have alignment := journal_alignment suffix (at_cutoff boundary) valid
  simpa only [empty, List.map_nil, List.foldl_nil] using alignment

def exported (records : List OwnerChoice) : Nat := (records.map OwnerChoice.commitment).sum

private theorem total_exports (source : Source) (records : List OwnerChoice) :
    ((records.map (keyed source)).map Choices.Choice.commitment).sum = exported records := by
  simp [exported, List.map_map, keyed, Function.comp_def]

private theorem positive_keyed {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) :
    ∀ c ∈ (choices boundary.journal).map (keyed source), 0 < c.commitment := by
  intro c member
  obtain ⟨choice, selected, rfl⟩ := List.mem_map.mp member
  exact (boundary.positiveExports choice selected).2

theorem cutoff_keys {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) :
    let s := beforeFunding boundary
    s.children.Nodup ∧ ∀ key,
      key ∈ s.children ↔ key ∈ (choices boundary.journal).map (fun c => source.childFor c.outcome) := by
  have totals := Choices.totals_from_initial (cash source) (frozen source) _ (positive_keyed boundary)
  dsimp only
  rw [(at_cutoff boundary).children]
  simpa [state, cash, frozen, List.map_map, Function.comp_def, keyed] using
    And.intro totals.distinct totals.complete

theorem fully_chosen {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope)
    (full : exported (choices boundary.journal) = frozen source)
    (nonempty : 0 < (beforeFunding boundary).children.length) :
    (beforeFunding boundary).assigned ≤ cash source ∧
      initialNeutral boundary ≤ (beforeFunding boundary).children.length - 1 := by
  have alignment := at_cutoff boundary
  have records : choices boundary.journal ≠ [] := by
    cases h : choices boundary.journal with
    | nil => simp [alignment.children, state, h, Choices.run, Choices.initial] at nonempty
    | cons => simp
  simpa only [initialNeutral, alignment.assigned, alignment.children] using!
    Choices.dust_from_initial (cash source) (frozen source) _ (positive_keyed boundary)
      (boundary.positiveFrozen records) ((total_exports source _).trans full)

theorem decomposition {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) (positive : 0 < frozen source)
    (allocated : exported (choices boundary.journal) ≤ frozen source) :
    let s := state source (choices boundary.journal)
    (beforeFunding boundary).assigned ≤ cash source ∧
      frozen source * initialNeutral boundary =
        cash source * (frozen source - exported (choices boundary.journal)) +
          ((s.children.map fun key => cash source * s.chosen key % frozen source)).sum := by
  have totals := Choices.totals_from_initial (cash source) (frozen source) _ (positive_keyed boundary)
  have chosen := totals.chosenTotal.trans (total_exports source _)
  have bound := neutral_decomposition (cash source) (frozen source) _ positive
    (chosen.symm ▸ allocated)
  let s := state source (choices boundary.journal)
  change assignedTotal (cash source) (frozen source) (s.children.map s.chosen) ≤ cash source ∧
    frozen source * neutralCash (cash source)
      (assignedTotal (cash source) (frozen source) (s.children.map s.chosen)) =
      cash source * (frozen source - (s.children.map s.chosen).sum) +
        (((s.children.map s.chosen).map fun k => cash source * k % frozen source)).sum at bound
  have assigned : s.assigned = assignedTotal (cash source) (frozen source)
      (s.children.map s.chosen) := totals.assignedTotal
  have chosenAt : (s.children.map s.chosen).sum = exported (choices boundary.journal) := chosen
  dsimp only
  rw [initialNeutral, (at_cutoff boundary).assigned]
  change s.assigned ≤ cash source ∧
    frozen source * neutralCash (cash source) s.assigned =
      cash source * (frozen source - exported (choices boundary.journal)) +
        (s.children.map fun key => cash source * s.chosen key % frozen source).sum
  rw [assigned]
  simpa only [chosenAt, List.map_map, Function.comp_def] using bound

theorem empty_choices {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope) (empty : choices boundary.journal = []) :
    initialNeutral boundary = cash source := by
  simp [initialNeutral, (at_cutoff boundary).assigned, state, empty, Choices.run,
    Choices.initial, neutralCash]

theorem grouped_funding {source : Source} {inScope : Child → Prop}
    (boundary : Boundary source inScope)
    (groups : List (List OwnerChoice)) (same : groups.flatten.Perm (choices boundary.journal))
    (nonempty : choices boundary.journal ≠ []) :
    let s := beforeFunding boundary
    let subtotal := fun key => (groups.map (cumulative source key)).sum
    let share := fun key => cash source * subtotal key / frozen source
    (∀ key, inScope key → s.chosen key = subtotal key ∧ s.gross key = share key) ∧
      s.assigned = (s.children.map share).sum ∧
      initialNeutral boundary = cash source - (s.children.map share).sum := by
  let records := choices boundary.journal
  let s := beforeFunding boundary
  let share := fun key => cash source * (groups.map (cumulative source key)).sum / frozen source
  have committed : Committed source records :=
    ⟨boundary.positiveFrozen nonempty, boundary.uniqueOwners, boundary.positiveExports⟩
  have alignment := at_cutoff boundary
  have allocation key := Inv11.GrossShare.grouping committed groups same key
  have projectedGross key : (state source records).gross key = share key := by
    simpa [share, cash, frozen, Inv11.GrossShare.branchAllocation,
      (Inv11.GrossShare.frozen_operands source.observation).1,
      (Inv11.GrossShare.frozen_operands source.observation).2] using
      congrArg Inv11.Allocation.parentCash (allocation key)
  have totals := Choices.totals_from_initial (cash source) (frozen source) _ (positive_keyed boundary)
  have assigned : s.assigned = (s.children.map share).sum := by
    rw [alignment.assigned, alignment.children]
    change (Choices.run (cash source) (frozen source) _).assigned = _
    rw [totals.assignedTotal]
    simp only [assignedTotal, List.map_map]
    congr 2
    exact funext fun key => (totals.grossAt key).symm.trans (projectedGross key)
  refine ⟨?_, assigned, ?_⟩
  · intro key member
    have slots := alignment.slots key member
    exact ⟨slots.1.trans (congrArg Inv11.Allocation.chosenCommitment (allocation key)),
      slots.2.2.trans (projectedGross key)⟩
  · exact congrArg (cash source - ·) assigned

private def exampleDeadline : Nat := SourceGuard.deadline 1

private def repeatedSource : Source := ⟨⟨5, 1, 2, 1⟩, fun outcome => outcome % 2⟩
private def first : OwnerChoice := ⟨11, 0, 7, 1⟩
private def second : OwnerChoice := ⟨12, 1, 8, 1⟩
private def revisit : OwnerChoice := ⟨13, 2, 9, 2⟩

private def repeatedBoundary : Boundary repeatedSource (· < 2) where
  forkTime := 1
  forkExists := by decide
  timestamp := exampleDeadline
  recoveryGuard := Nat.le_refl _
  initial := Choices.initial
  clean := ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, rfl⟩⟩
  journal := [⟨2, .choose first⟩, ⟨3, .foreignChoice 9 10 5 3⟩,
    ⟨4, .choose second⟩, ⟨5, .choose revisit⟩]
  valid := by
    intro entry member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl | rfl <;>
      simp [Valid, SourceGuard.choose, SourceGuard.deadline, repeatedSource, first, second, revisit]
  uniqueOwners := by decide
  positiveExports := by
    intro choice member
    change choice ∈ [first, second, revisit] at member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl <;> decide
  positiveFrozen := fun _ => by decide

theorem repeated_child_example :
    let s := beforeFunding repeatedBoundary
    s.children.length = 2 ∧ s.chosen 0 = 3 ∧ s.gross 0 = 3 ∧
      s.gross 1 = 1 ∧ s.assigned = 4 ∧ initialNeutral repeatedBoundary = 1 := by decide

theorem grouped_example :
    let groups := [[first], [second, revisit]]
    initialNeutral repeatedBoundary =
      cash repeatedSource - ((beforeFunding repeatedBoundary).children.map fun key =>
        cash repeatedSource * (groups.map (cumulative repeatedSource key)).sum /
          frozen repeatedSource).sum :=
  (grouped_funding repeatedBoundary [[first], [second, revisit]] (List.Perm.refl _) (by decide)).2.2

private def partialSource : Source := ⟨⟨100, 2, 0, 0⟩, id⟩

private def partialBoundary : Boundary partialSource (· = 0) where
  forkTime := 1
  forkExists := by decide
  timestamp := exampleDeadline
  recoveryGuard := Nat.le_refl _
  initial := Choices.initial
  clean := ⟨rfl, rfl, fun _ _ => ⟨rfl, rfl, rfl⟩⟩
  journal := [⟨2, .choose first⟩]
  valid := by
    intro entry member
    obtain rfl := List.mem_singleton.mp member
    exact ⟨by simp [SourceGuard.choose, SourceGuard.deadline], rfl⟩
  uniqueOwners := by decide
  positiveExports := by
    intro choice member
    change choice ∈ [first] at member
    obtain rfl := List.mem_singleton.mp member
    decide
  positiveFrozen := fun _ => by decide

theorem partial_example :
    exported (choices partialBoundary.journal) < frozen partialSource ∧
      (beforeFunding partialBoundary).children.length = 1 ∧
      initialNeutral partialBoundary = 50 ∧
      (beforeFunding partialBoundary).children.length - 1 < initialNeutral partialBoundary := by decide

#print axioms at_cutoff
#print axioms refreeze_at_recovery
#print axioms after_cutoff
#print axioms cutoff_keys
#print axioms fully_chosen
#print axioms decomposition
#print axioms empty_choices
#print axioms grouped_funding
#print axioms repeated_child_example
#print axioms grouped_example
#print axioms partial_example

end Inv12.RecoveryBoundary
