import Caps

namespace Inv03.FinalityCheckpoint

open Inv03.OperandCaps

/-- Each slot describes a still-live question at the post-fee cut. -/
structure Slot where
  units : Nat
  deadline : Nat

def due (s : Slot) (clock minimum : Nat) : Bool :=
  s.deadline != 0 && decide (s.deadline < clock) && decide (minimum < clock)

def released (s : Slot) (clock minimum : Nat) : Nat :=
  if due s clock minimum then s.units else 0

def remaining (s : Slot) (clock minimum : Nat) : Nat :=
  if due s clock minimum then 0 else s.units

theorem maturity_debit (slots : List Slot) (clock minimum : Nat) :
    Debit (slots.map Slot.units) (slots.map (remaining · clock minimum))
      (slots.map (released · clock minimum)).sum := by
  induction slots with
  | nil => exact .nil
  | cons s tail ih =>
    cases h : due s clock minimum
    · simpa [remaining, released, h] using Debit.cons (old := s.units) (d := 0) (by omega) ih
    · simpa [remaining, released, h] using Debit.cons (old := s.units) (d := s.units) (by omega) ih

/-- The previous prefix may be any uint256, including one near wraparound.
The new prefix is the sum of that word and the independently scheduled live
weights. The book invariant supplies the bound needed to decode their sum. -/
theorem reserve_prefix (slots : List Slot) (clock minimum total : Nat)
    (previous current : BitVec 256)
    (book : BookHistory total (slots.map Slot.units))
    (readPrefix : current = previous + BitVec.ofNat 256 (slots.map (released · clock minimum)).sum) :
    (current - previous).toNat = (slots.map (released · clock minimum)).sum ∧
    BookHistory (total - (current - previous).toNat) (slots.map (remaining · clock minimum)) := by
  have debit := maturity_debit slots clock minimum
  have balance := debit.balance
  obtain ⟨eqSum, cap⟩ := book.accounting
  unfold limit at cap
  have fit : (slots.map (released · clock minimum)).sum < 2^256 := by omega
  have decoded : (current - previous).toNat = (slots.map (released · clock minimum)).sum := by
    rw [readPrefix, BitVec.add_comm, BitVec.add_sub_cancel]
    exact Nat.mod_eq_of_lt fit
  exact ⟨decoded, decoded ▸ book.reduce debit⟩

/-- Contributions already counted at both cuts may span arbitrarily many
word wraps. Each live row contributes only when its scheduled deadline passes. -/
inductive IndexRow where
  | counted (units : Nat)
  | live (slot : Slot)

def openingWord : IndexRow → BitVec 256
  | .counted n => BitVec.ofNat 256 n
  | .live _ => 0

def closingWord (clock minimum : Nat) : IndexRow → BitVec 256
  | .counted n => BitVec.ofNat 256 n
  | .live s => BitVec.ofNat 256 (released s clock minimum)

def liveSlot : IndexRow → Option Slot
  | .counted _ => none
  | .live s => some s

theorem prefix_difference (rows : List IndexRow) (clock minimum : Nat) :
    (rows.map (closingWord clock minimum)).sum = (rows.map openingWord).sum +
      BitVec.ofNat 256 (((rows.filterMap liveSlot).map (released · clock minimum)).sum) := by
  induction rows with
  | nil => rfl
  | cons row tail ih =>
    cases row <;>
      simp [openingWord, closingWord, liveSlot, ih, BitVec.ofNat_add,
        BitVec.add_assoc]
    -- Lean 4.36's simp leaves the counted-row case too; it closes by definitional unfolding.
    all_goals first
      | rfl
      | rw [← BitVec.add_assoc, BitVec.add_comm (BitVec.ofNat 256 _) _, BitVec.add_assoc]

theorem indexed_history (rows : List IndexRow) (clock minimum total : Nat)
    (previous current : BitVec 256)
    (book : BookHistory total ((rows.filterMap liveSlot).map Slot.units))
    (previousRead : previous = (rows.map openingWord).sum)
    (currentRead : current = (rows.map (closingWord clock minimum)).sum) :
    BookHistory (total - (current - previous).toNat)
      ((rows.filterMap liveSlot).map (remaining · clock minimum)) :=
  (reserve_prefix _ _ _ _ previous current book (by
    rw [previousRead, currentRead, prefix_difference])).2

example : let slots : List Slot := [⟨5, 3⟩, ⟨7, 4⟩, ⟨9, 0⟩, ⟨6, 3⟩]
    (slots.map (released · 4 2)).sum = 11 ∧
    slots.map (remaining · 4 2) = [0, 7, 9, 0] ∧
    (slots.map (released · 4 4)).sum = 0 := by decide

#print axioms prefix_difference
#print axioms indexed_history
#print axioms maturity_debit
#print axioms reserve_prefix

end Inv03.FinalityCheckpoint
