import Inv12Source

namespace Inv12

set_option autoImplicit false

def assignedTotal (cash commitment : Nat) (chosen : List Nat) : Nat :=
  (chosen.map fun weight => grossCash cash weight commitment).sum

/-- The coordinator's delta replaces exactly one branch's contribution to assignedCash. -/
theorem choice_preserves_assigned (cash commitment prior exported : Nat)
    (before after : List Nat) :
    assignDelta (assignedTotal cash commitment (before ++ prior :: after))
        (grossCash cash prior commitment) (grossCash cash (addChoice prior exported) commitment) =
      assignedTotal cash commitment (before ++ addChoice prior exported :: after) := by
  have monotone : grossCash cash prior commitment ≤
      grossCash cash (addChoice prior exported) commitment := by
    unfold grossCash addChoice
    exact Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
  simp [assignedTotal, assignDelta, List.sum_append_nat]
  omega

/-- Successful choices for a fixed source, tracking one slot per selected child. -/
inductive ChoiceTrace (cash commitment : Nat) : List Nat → Nat → Prop where
  | start (branches : Nat) : ChoiceTrace cash commitment (List.replicate branches 0) 0
  | choose (before after : List Nat) (prior exported assigned : Nat)
      (trace : ChoiceTrace cash commitment (before ++ prior :: after) assigned) :
      ChoiceTrace cash commitment (before ++ addChoice prior exported :: after)
        (assignDelta assigned (grossCash cash prior commitment)
          (grossCash cash (addChoice prior exported) commitment))

theorem assigned_from_choices (cash commitment : Nat) {chosen : List Nat} {assigned : Nat}
    (trace : ChoiceTrace cash commitment chosen assigned) :
    assigned = assignedTotal cash commitment chosen := by
  induction trace with
  | start branches =>
    simp [assignedTotal, grossCash, List.map_replicate]
  | choose before after prior exported assigned _ ih =>
    rw [ih]
    exact choice_preserves_assigned cash commitment prior exported before after

private def remainders (cash commitment : Nat) (chosen : List Nat) : Nat :=
  (chosen.map fun weight => cash * weight % commitment).sum

private theorem scaled_total (cash commitment : Nat) (chosen : List Nat) :
    commitment * assignedTotal cash commitment chosen + remainders cash commitment chosen =
      cash * chosen.sum := by
  induction chosen with
  | nil => simp [assignedTotal, remainders]
  | cons weight tail ih =>
    have head := Nat.mod_add_div (cash * weight) commitment
    simp only [assignedTotal, remainders, List.map_cons, List.sum_cons, Nat.mul_add] at *
    unfold grossCash at *
    omega

private theorem remainder_bound (cash commitment : Nat) (chosen : List Nat)
    (positive : 0 < commitment) (nonempty : 0 < chosen.length) :
    remainders cash commitment chosen < commitment * chosen.length := by
  induction chosen with
  | nil => simp at nonempty
  | cons weight tail ih =>
    have head := Nat.mod_lt (cash * weight) positive
    simp only [remainders, List.map_cons, List.sum_cons, List.length_cons, Nat.mul_succ] at *
    cases tail with
    | nil => simpa using head
    | cons next rest =>
      have bound := ih (by simp)
      omega

/-- For a partial allocation, the scaled neutral balance includes unchosen principal's
    pro rata cash as well as the sum of branch remainders. -/
theorem neutral_decomposition (cash commitment : Nat) (chosen : List Nat)
    (positive : 0 < commitment) (allocated : chosen.sum ≤ commitment) :
    assignedTotal cash commitment chosen ≤ cash ∧
      commitment * neutralCash cash (assignedTotal cash commitment chosen) =
        cash * (commitment - chosen.sum) + remainders cash commitment chosen := by
  have scaled := scaled_total cash commitment chosen
  have upper := Nat.mul_le_mul_left cash allocated
  have assigned : assignedTotal cash commitment chosen ≤ cash := by
    apply Nat.le_of_mul_le_mul_left _ positive
    rw [Nat.mul_comm commitment cash]
    omega
  refine ⟨assigned, ?_⟩
  unfold neutralCash
  rw [Nat.mul_sub_left_distrib, Nat.mul_sub_left_distrib, Nat.mul_comm commitment cash]
  omega

/-- Full allocation bounds the initial neutral balance by b - 1 raw cash units.
    Use one slot per nonempty branch in production. The arithmetic also permits zero weights. -/
theorem fully_chosen_floor_dust (cash commitment : Nat) (chosen : List Nat)
    (positive : 0 < commitment) (nonempty : 0 < chosen.length)
    (fully_chosen : chosen.sum = commitment) :
    assignedTotal cash commitment chosen ≤ cash ∧
      neutralCash cash (assignedTotal cash commitment chosen) ≤ chosen.length - 1 := by
  obtain ⟨assigned, scaled⟩ := neutral_decomposition cash commitment chosen positive (Nat.le_of_eq fully_chosen)
  simp [fully_chosen] at scaled
  have bound := remainder_bound cash commitment chosen positive nonempty
  rw [← scaled] at bound
  have strict := Nat.lt_of_mul_lt_mul_left bound
  exact ⟨assigned, by omega⟩

theorem fully_chosen_trace_floor_dust (cash commitment : Nat) (chosen : List Nat)
    (assigned : Nat) (trace : ChoiceTrace cash commitment chosen assigned)
    (positive : 0 < commitment) (nonempty : 0 < chosen.length)
    (fully_chosen : chosen.sum = commitment) :
    assigned ≤ cash ∧ neutralCash cash assigned ≤ chosen.length - 1 := by
  rw [assigned_from_choices cash commitment trace]
  exact fully_chosen_floor_dust cash commitment chosen positive nonempty fully_chosen

/-- One branch and one unchosen commitment unit can leave 50 raw cash units. -/
theorem partial_exceeds_dust :
    [1].sum < 2 ∧ neutralCash 100 (assignedTotal 100 2 [1]) > [1].length - 1 := by
  decide

#print axioms choice_preserves_assigned
#print axioms assigned_from_choices
#print axioms neutral_decomposition
#print axioms fully_chosen_floor_dust
#print axioms fully_chosen_trace_floor_dust
#print axioms partial_exceeds_dust

end Inv12
