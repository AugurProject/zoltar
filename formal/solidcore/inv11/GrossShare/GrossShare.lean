import Inv11
import Choices

namespace Inv11.GrossShare

set_option autoImplicit false

open Inv12.Choices (Child)

-- Observations at the first committed coordinator freeze for this source.
structure Seal where
  bookCash : Nat
  activeCommitment : Nat
  currentCommitment : Nat
  nextCommitment : Nat

def snapshot (observation : Seal) : Snapshot :=
  freeze none observation.bookCash observation.activeCommitment observation.currentCommitment observation.nextCommitment

theorem frozen_operands (observation : Seal) :
    (snapshot observation).cash = observation.bookCash ∧
    (snapshot observation).commitment =
      observation.activeCommitment + observation.currentCommitment + observation.nextCommitment := by
  rw [snapshot, freeze_reads_snapshot]
  exact ⟨rfl, rfl⟩

theorem later_freeze (observation later : Seal) :
    freeze (some (snapshot observation)) later.bookCash later.activeCommitment
      later.currentCommitment later.nextCommitment = snapshot observation :=
  refreeze_preserves_snapshot ..

structure OwnerChoice where
  owner : Nat
  outcome : Nat
  rep : Nat
  commitment : Nat

-- Fixed to one source. The projection uses the actual child key returned by preparation.
structure Source where
  observation : Seal
  childFor : Nat → Child

def keyed (source : Source) (choice : OwnerChoice) : Inv12.Choices.Choice :=
  ⟨source.childFor choice.outcome, choice.rep, choice.commitment⟩

-- Inv11's outcome slot is instantiated with the actual branch storage key.
def allocationChoice (source : Source) (choice : OwnerChoice) : Inv11.Choice :=
  ⟨choice.owner, source.childFor choice.outcome, choice.commitment⟩

def state (source : Source) (choices : List OwnerChoice) : Inv12.Choices.State :=
  Inv12.Choices.run (snapshot source.observation).cash (snapshot source.observation).commitment
    (choices.map (keyed source))

-- The projected prefix contains committed choices only, including successful child import.
-- Completeness, initialization and the concrete storage frame are source correspondence premises.
structure Committed (source : Source) (choices : List OwnerChoice) : Prop where
  denominator : 0 < (snapshot source.observation).commitment
  uniqueOwners : (choices.map OwnerChoice.owner).Nodup
  positiveExports : ∀ choice ∈ choices, 0 < choice.rep ∧ 0 < choice.commitment

def cumulative (source : Source) (child : Child) (choices : List OwnerChoice) : Nat :=
  ((choices.filter fun c => source.childFor c.outcome == child).map OwnerChoice.commitment).sum

private theorem keyed_sum (source : Source) (child : Child) (choices : List OwnerChoice) :
    (((choices.map (keyed source)).filter fun c => c.child == child).map
      Inv12.Choices.Choice.commitment).sum = cumulative source child choices := by
  induction choices with
  | nil => rfl
  | cons choice rest ih =>
    by_cases h : source.childFor choice.outcome = child <;>
      simp [keyed, cumulative, h] at ih ⊢ <;> simp [ih]

private theorem allocation_sum (source : Source) (child : Child) (choices : List OwnerChoice) :
    chosen child (choices.map (allocationChoice source)) = cumulative source child choices := by
  induction choices with
  | nil => rfl
  | cons choice rest ih =>
    simp only [chosen, List.map_cons, List.sum_cons, List.map_map, cumulative] at ih ⊢
    by_cases h : source.childFor choice.outcome = child <;>
      simp [weight, allocationChoice, h, ih]

theorem derived_share {source : Source} {choices : List OwnerChoice}
    (committed : Committed source choices) (child : Child) :
    (state source choices).chosen child = cumulative source child choices ∧
    (state source choices).gross child =
      source.observation.bookCash * cumulative source child choices /
        (source.observation.activeCommitment + source.observation.currentCommitment +
          source.observation.nextCommitment) := by
  have positive : ∀ c ∈ choices.map (keyed source), 0 < c.commitment := by
    intro c member
    obtain ⟨choice, h, rfl⟩ := List.mem_map.mp member
    exact (committed.positiveExports choice h).2
  have totals := Inv12.Choices.totals_from_initial (snapshot source.observation).cash
    (snapshot source.observation).commitment _ positive
  have chosenAt : (state source choices).chosen child = cumulative source child choices :=
    (totals.chosenAt child).trans (keyed_sum source child choices)
  refine ⟨chosenAt, ?_⟩
  have grossAt := totals.grossAt child
  change (state source choices).gross child =
    Inv12.grossCash (snapshot source.observation).cash ((state source choices).chosen child)
      (snapshot source.observation).commitment at grossAt
  rw [chosenAt, (frozen_operands source.observation).1, (frozen_operands source.observation).2] at grossAt
  exact grossAt

def branchAllocation (source : Source) (choices : List OwnerChoice) (child : Child) :
    Allocation :=
  ⟨(state source choices).chosen child, (state source choices).gross child⟩

theorem agrees_with_inv11 {source : Source} {choices : List OwnerChoice}
    (committed : Committed source choices) (child : Child) :
    branchAllocation source choices child =
      Inv11.run (snapshot source.observation) child (choices.map (allocationChoice source)) := by
  rw [cash_follows_chosen _ _ _ committed.denominator, allocation_sum]
  obtain ⟨chosenAt, grossAt⟩ := derived_share committed child
  simp only [branchAllocation, chosenAt, grossAt, (frozen_operands source.observation).1,
    (frozen_operands source.observation).2]

theorem floor_bounds {source : Source} {choices : List OwnerChoice}
    (committed : Committed source choices) (child : Child) :
    let k := (state source choices).chosen child
    let q := (state source choices).gross child
    let K := (snapshot source.observation).commitment
    q * K ≤ source.observation.bookCash * k ∧ source.observation.bookCash * k < (q + 1) * K := by
  have bounds := gross_floor (snapshot source.observation) child
    (choices.map (allocationChoice source)) committed.denominator
  rw [allocation_sum, ← agrees_with_inv11 committed] at bounds
  simpa only [branchAllocation, (derived_share committed child).1,
    (frozen_operands source.observation).1] using bounds

-- At the final committed choose, mulDiv reads the snapshot and the just-updated branch.
theorem choice_operands {source : Source} {prior : List OwnerChoice} {choice : OwnerChoice}
    (committed : Committed source (prior ++ [choice])) :
    let child := source.childFor choice.outcome
    let s := state source (prior ++ [choice])
    let k := cumulative source child prior + choice.commitment
    s.chosen child = k ∧ s.gross child =
      source.observation.bookCash * k /
        (source.observation.activeCommitment + source.observation.currentCommitment +
          source.observation.nextCommitment) := by
  simpa [cumulative, List.sum_append_nat] using
    derived_share committed (source.childFor choice.outcome)

theorem reordering {source : Source} {xs ys : List OwnerChoice}
    (left : Committed source xs) (right : Committed source ys) (same : xs.Perm ys)
    (child : Child) :
    branchAllocation source xs child = branchAllocation source ys child := by
  rw [agrees_with_inv11 left, agrees_with_inv11 right]
  exact Inv11.reordering _ _ left.denominator (same.map (allocationChoice source))

theorem grouping {source : Source} {choices : List OwnerChoice}
    (committed : Committed source choices) (groups : List (List OwnerChoice))
    (same : groups.flatten.Perm choices) (child : Child) :
    let k := (groups.map (cumulative source child)).sum
    branchAllocation source choices child =
      ⟨k, source.observation.bookCash * k /
        (source.observation.activeCommitment + source.observation.currentCommitment +
          source.observation.nextCommitment)⟩ := by
  have flatten : (groups.map (List.map (allocationChoice source))).flatten =
      groups.flatten.map (allocationChoice source) := by
    induction groups with
    | nil => rfl
    | cons group rest ih => simp
  have grouped := Inv11.grouping (snapshot source.observation) child
    (choices.map (allocationChoice source)) (groups.map (List.map (allocationChoice source)))
    committed.denominator (flatten ▸ same.map (allocationChoice source))
  rw [agrees_with_inv11 committed]
  simpa [subtotals, List.map_map, Function.comp_def, allocation_sum,
    (frozen_operands source.observation).1, (frozen_operands source.observation).2] using grouped

-- Two one-unit choices share a key, with a different child visited in between.
-- The two individual floors would sum to zero. Their cumulative floor is one.
theorem interleaved_example :
    let source : Source := ⟨⟨3, 1, 2, 1⟩, fun outcome => outcome % 2⟩
    let a : OwnerChoice := ⟨11, 0, 7, 1⟩
    let b : OwnerChoice := ⟨12, 1, 8, 1⟩
    let c : OwnerChoice := ⟨13, 2, 9, 1⟩
    let s := state source [a, b, c]
    s.chosen 0 = 2 ∧ s.gross 0 = 1 ∧ s.chosen 1 = 1 ∧ s.gross 1 = 0 ∧
      s.chosen 2 = 0 ∧ s.gross 2 = 0 ∧
      (state source [c, a, b]).gross 0 = 1 := by decide

#print axioms interleaved_example
#print axioms frozen_operands
#print axioms later_freeze
#print axioms derived_share
#print axioms agrees_with_inv11
#print axioms floor_bounds
#print axioms choice_operands
#print axioms reordering
#print axioms grouping

end Inv11.GrossShare
