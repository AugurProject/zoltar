import Caps
import HoldingIndex

namespace Inv03.HoldingCheckpoint

open Inv03.OperandCaps Inv04Current Inv04HoldingIndex

/-- The active census can include questions outside the holding-fee schedule.
Keep their positions in the census while advancing each scheduled question. -/
inductive Census (before after : Nat) (funded : Bool) :
    List FeeSlice → List Nat → List Nat → Prop where
  | nil : Census before after funded [] [] []
  | idle (weight : Nat) : Census before after funded qs old new →
      Census before after funded qs (weight :: old) (weight :: new)
  | stream (q : FeeSlice) : Census before after funded qs old new →
      Census before after funded (q :: qs) (q.units :: old)
        ((q.advance before after funded).units :: new)

/-- The selected snapshot can have its own stream start. Materializing it
directly at the new clock agrees with advancing its prior materialization,
including an expired stream and an interval with unfunded fees. -/
theorem materialize_after (q : FeeSlice) (stored start before after : Nat)
    (seconds : Nat → Nat) (funded : Bool)
    (opening : q.units = stored - storedDebit q seconds start before)
    (started : start ≤ before) (forward : before ≤ after)
    (mono : ∀ a b, a ≤ b → seconds a ≤ seconds b)
    (interval : ∀ t, before ≤ t → t ≤ after →
      seconds t = seconds before + (if funded then t - before else 0)) :
    (q.advance before after funded).units = stored - storedDebit q seconds start after := by
  have unclipped (t : Nat) : storedDebit q seconds start t =
      q.rate * (seconds (min t q.deadline) - seconds start) := by
    unfold storedDebit
    split
    · rfl
    · rename_i h
      rw [Nat.sub_eq_zero_of_le (mono _ _ (by omega)), Nat.mul_zero]
  have grows : storedDebit q seconds start before ≤ storedDebit q seconds start after := by
    rw [unclipped, unclipped]
    exact Nat.mul_le_mul_left _ (Nat.sub_le_sub_right (mono _ _ (by omega)) _)
  have delta := stored_debit_delta q seconds start before after started forward funded mono interval
  change q.units - q.debit before after funded = _
  omega

inductive Slot where
  | idle (units : Nat)
  | stream (q : FeeSlice) (stored start : Nat)

def Slot.weight (seconds : Nat → Nat) (clock : Nat) : Slot → Nat
  | .idle units => units
  | .stream q stored start => stored - storedDebit q seconds start clock

def Slot.schedule : Slot → Option FeeSlice
  | .idle _ => none
  | .stream q _ _ => some q

def Slot.atOpening (seconds : Nat → Nat) (clock : Nat) : Slot → Prop
  | .idle _ => True
  | .stream q stored start => start ≤ clock ∧ q.units = stored - storedDebit q seconds start clock

theorem snapshot_census (slots : List Slot) (before after : Nat) (funded : Bool)
    (seconds : Nat → Nat) (opening : ∀ slot ∈ slots, slot.atOpening seconds before)
    (forward : before ≤ after) (mono : ∀ a b, a ≤ b → seconds a ≤ seconds b)
    (interval : ∀ t, before ≤ t → t ≤ after →
      seconds t = seconds before + (if funded then t - before else 0)) :
    Census before after funded (slots.filterMap Slot.schedule)
      (slots.map (Slot.weight seconds before)) (slots.map (Slot.weight seconds after)) := by
  induction slots with
  | nil => exact .nil
  | cons slot slots ih =>
    have tail := ih (fun s hs => opening s (.tail _ hs))
    cases slot with
    | idle units => exact .idle units tail
    | stream q stored start =>
      obtain ⟨started, old⟩ := opening (.stream q stored start) (.head _)
      have new := materialize_after q stored start before after seconds funded old started forward mono interval
      simpa only [List.filterMap_cons, Slot.schedule, List.map_cons, Slot.weight, ← old, ← new]
        using Census.stream q tail

theorem census_debit {qs old new before after funded}
    (census : Census before after funded qs old new)
    (valid : ∀ q ∈ qs, q.Valid before) (forward : before ≤ after) :
    Debit old new (holdingDebit qs before after funded) := by
  induction census with
  | nil => exact .nil
  | idle weight tail ih =>
    simpa using Debit.cons (old := weight) (d := 0) (by omega) (ih valid)
  | stream q tail ih =>
    have h := valid q (.head _)
    have budget := q.clock_budget before after funded forward
    have fits : q.debit before after funded ≤ q.units := by
      by_cases zero : q.units = 0
      · have := h.reserved zero
        omega
      · have := h.strict (Nat.pos_of_ne_zero zero)
        omega
    exact .cons fits (ih (fun x hx => valid x (.tail _ hx)))

/-- The charged total uses the physical index integral from HoldingIndex;
each live slot is materialized independently. No equality of their debits
or fit of the individual debits is supplied by the caller. -/
theorem checkpoint_history {g s after funded old new}
    (trace : Reachable g s) (positive : 0 < g) (forward : s.clock ≤ after)
    (width : after < 2^48) (book : BookHistory s.book.units old)
    (census : Census s.clock after funded s.slices old new) :
    BookHistory (checkpoint g s after funded).book.units new := by
  have inv := reachable_invariant trace positive
  have change := census_debit census inv.valid forward
  rw [← (reachable_debit trace positive forward width).1] at change
  have reduced := BookHistory.reduce book change
  unfold checkpoint
  split
  · exact reduced
  · rename_i disabled
    simpa [indexedDebit, disabled] using reduced

theorem checkpoint_caps {g s after funded old new q}
    (trace : Reachable g s) (positive : 0 < g) (forward : s.clock ≤ after)
    (width : after < 2^48) (book : BookHistory s.book.units old)
    (census : Census s.clock after funded s.slices old new)
    (question : QuestionHistory q) :
    q < OperandCaps.limit ∧ (checkpoint g s after funded).book.units < OperandCaps.limit :=
  operand_caps question (checkpoint_history trace positive forward width book census)

theorem snapshot_history {g s after funded} (slots : List Slot) (seconds : Nat → Nat)
    (trace : Reachable g s) (positive : 0 < g) (forward : s.clock ≤ after)
    (width : after < 2^48) (schedule : slots.filterMap Slot.schedule = s.slices)
    (book : BookHistory s.book.units (slots.map (Slot.weight seconds s.clock)))
    (opening : ∀ slot ∈ slots, slot.atOpening seconds s.clock)
    (mono : ∀ a b, a ≤ b → seconds a ≤ seconds b)
    (interval : ∀ t, s.clock ≤ t → t ≤ after →
      seconds t = seconds s.clock + (if funded then t - s.clock else 0)) :
    BookHistory (checkpoint g s after funded).book.units (slots.map (Slot.weight seconds after)) := by
  have census := snapshot_census slots s.clock after funded seconds opening forward mono interval
  exact checkpoint_history trace positive forward width book (schedule ▸ census)

private def exampleStream : FeeSlice := ⟨15, 8, 2, 6⟩

theorem clipped_checkpoint_example :
    Debit [15, 7] [9, 7] 6 ∧
    19 - storedDebit exampleStream id 1 8 = 9 := by
  have census : Census 3 8 true [exampleStream] [15, 7] [9, 7] :=
    .stream exampleStream (.idle 7 .nil)
  have valid : exampleStream.Valid 3 :=
    ⟨by decide, by decide, by decide⟩
  have debit := census_debit census (by simpa using valid) (by decide)
  have materialized := materialize_after exampleStream 19 1 3 8 id true rfl
    (by decide) (by decide) (fun _ _ h => h) (by intros; simp; omega)
  exact ⟨debit, materialized.symm⟩

#print axioms snapshot_census
#print axioms snapshot_history
#print axioms materialize_after
#print axioms clipped_checkpoint_example
#print axioms census_debit
#print axioms checkpoint_history
#print axioms checkpoint_caps

end Inv03.HoldingCheckpoint
