import Std
import Inv11Source

namespace Inv11

structure Snapshot where
  cash : Nat
  commitment : Nat

def freeze (frozen : Option Snapshot) (sealedCash active current next : Nat) : Snapshot :=
  frozen.getD ⟨sealedCash, sourceCommitment active current next⟩

theorem freeze_reads_snapshot (cash active current next : Nat) :
    freeze none cash active current next = ⟨cash, active + current + next⟩ := rfl

theorem refreeze_preserves_snapshot (snapshot : Snapshot) (cash active current next : Nat) :
    freeze (some snapshot) cash active current next = snapshot := rfl

structure Choice where
  owner : Nat
  outcome : Nat
  exportedCommitment : Nat

def weight (branch : Nat) (choice : Choice) : Nat :=
  if choice.outcome = branch then choice.exportedCommitment else 0

def chosen (branch : Nat) (choices : List Choice) : Nat :=
  (choices.map (weight branch)).sum

structure Allocation where
  chosenCommitment : Nat
  parentCash : Nat

def advance (snapshot : Snapshot) (branch : Nat) (allocation : Allocation)
    (choice : Choice) : Allocation :=
  if choice.outcome = branch then
    let k := addCommitment allocation.chosenCommitment choice.exportedCommitment
    ⟨k, grossCash snapshot.cash k snapshot.commitment⟩
  else allocation

def run (snapshot : Snapshot) (branch : Nat) (choices : List Choice) : Allocation :=
  choices.foldl (advance snapshot branch) ⟨0, 0⟩

private theorem fold (snapshot : Snapshot) (branch : Nat) (choices : List Choice) (k : Nat) :
    choices.foldl (advance snapshot branch) ⟨k, grossCash snapshot.cash k snapshot.commitment⟩ =
      ⟨k + chosen branch choices, grossCash snapshot.cash (k + chosen branch choices) snapshot.commitment⟩ := by
  induction choices generalizing k with
  | nil => simp [chosen]
  | cons choice choices ih =>
    rw [List.foldl_cons]
    by_cases h : choice.outcome = branch
    · simpa [advance, weight, h, chosen, addCommitment, Nat.add_assoc] using
        ih (k + choice.exportedCommitment)
    · simpa [advance, weight, h, chosen] using ih k

theorem cash_follows_chosen (snapshot : Snapshot) (branch : Nat) (choices : List Choice)
    (_positive : 0 < snapshot.commitment) :
    run snapshot branch choices =
      ⟨chosen branch choices, snapshot.cash * chosen branch choices / snapshot.commitment⟩ := by
  simpa [run, grossCash] using fold snapshot branch choices 0

theorem frozen_source_share (sealedCash active current next : Nat) (branch : Nat)
    (choices : List Choice) (positive : 0 < active + current + next) :
    (run (freeze none sealedCash active current next) branch choices).parentCash =
      sealedCash * chosen branch choices / (active + current + next) := by
  rw [freeze_reads_snapshot, cash_follows_chosen]
  exact positive

theorem gross_floor (snapshot : Snapshot) (branch : Nat) (choices : List Choice)
    (positive : 0 < snapshot.commitment) :
    let k := chosen branch choices
    let q := (run snapshot branch choices).parentCash
    q * snapshot.commitment ≤ snapshot.cash * k ∧
      snapshot.cash * k < (q + 1) * snapshot.commitment := by
  rw [cash_follows_chosen snapshot branch choices positive]
  exact ⟨Nat.div_mul_le_self .., (Nat.div_lt_iff_lt_mul positive).mp (Nat.lt_succ_self _)⟩

private theorem chosen_perm (branch : Nat) {xs ys : List Choice} (perm : xs.Perm ys) :
    chosen branch xs = chosen branch ys := by
  induction perm with
  | nil => rfl
  | cons choice _ ih => simpa [chosen] using congrArg (weight branch choice + ·) ih
  | swap x y rest => simp [chosen, Nat.add_left_comm]
  | trans _ _ ih₁ ih₂ => exact ih₁.trans ih₂

theorem reordering (snapshot : Snapshot) (branch : Nat) {xs ys : List Choice}
    (positive : 0 < snapshot.commitment) (perm : xs.Perm ys) :
    run snapshot branch xs = run snapshot branch ys := by
  rw [cash_follows_chosen snapshot branch xs positive, cash_follows_chosen snapshot branch ys positive,
      chosen_perm branch perm]

def subtotals (branch : Nat) (groups : List (List Choice)) : Nat :=
  (groups.map (chosen branch)).sum

private theorem chosen_flatten (branch : Nat) (groups : List (List Choice)) :
    chosen branch groups.flatten = subtotals branch groups := by
  induction groups with
  | nil => rfl
  | cons group groups ih =>
    simpa [chosen, subtotals, List.sum_append_nat] using
      congrArg (chosen branch group + ·) ih

theorem grouping (snapshot : Snapshot) (branch : Nat) (choices : List Choice)
    (groups : List (List Choice)) (positive : 0 < snapshot.commitment)
    (sameChoices : groups.flatten.Perm choices) :
    run snapshot branch choices =
      ⟨subtotals branch groups, snapshot.cash * subtotals branch groups / snapshot.commitment⟩ := by
  rw [← reordering snapshot branch positive sameChoices,
      cash_follows_chosen snapshot branch groups.flatten positive, chosen_flatten]

theorem same_branch_totals (snapshot : Snapshot) (branch : Nat) (xs ys : List Choice)
    (positive : 0 < snapshot.commitment) (same : chosen branch xs = chosen branch ys) :
    run snapshot branch xs = run snapshot branch ys := by
  rw [cash_follows_chosen snapshot branch xs positive, cash_follows_chosen snapshot branch ys positive, same]

#print axioms freeze_reads_snapshot
#print axioms refreeze_preserves_snapshot
#print axioms cash_follows_chosen
#print axioms frozen_source_share
#print axioms gross_floor
#print axioms reordering
#print axioms grouping
#print axioms same_branch_totals

end Inv11
