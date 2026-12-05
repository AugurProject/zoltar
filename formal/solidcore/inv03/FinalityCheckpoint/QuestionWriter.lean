import Finality

namespace Inv03.FinalityCheckpoint

open Inv03.OperandCaps

abbrev PrefixRead := Nat → BitVec 256

def contribution (deadline : Nat) (delta : BitVec 256) (cut : Nat) : BitVec 256 :=
  if deadline ≠ 0 ∧ deadline ≤ cut then delta else 0

def addDeadline (read : PrefixRead) (deadline : Nat) (delta : BitVec 256) : PrefixRead :=
  fun cut => read cut + contribution deadline delta cut

def slotRead (s : Slot) (cut : Nat) := contribution s.deadline (BitVec.ofNat 256 s.units) cut

/-- The three live-input arms of writeQuestion, followed by its frozen-input frame. -/
def writeQuestion (read : PrefixRead) (old next : Slot) (wasFrozen freeze : Bool) : PrefixRead :=
  let prior := BitVec.ofNat 256 old.units
  let fresh := BitVec.ofNat 256 next.units
  if wasFrozen then read
  else if freeze then addDeadline read old.deadline (-prior)
  else if old.deadline = next.deadline then addDeadline read next.deadline (fresh - prior)
  else addDeadline (addDeadline read old.deadline (-prior)) next.deadline fresh

theorem writer_read (others : PrefixRead) (old next : Slot) (freeze : Bool) (cut : Nat) :
    writeQuestion (fun t => others t + slotRead old t) old next false freeze cut =
      others cut + (if freeze then 0 else slotRead next cut) := by
  have replace (x y : BitVec 256) : x + (y - x) = y := by
    rw [BitVec.add_comm, BitVec.sub_add_cancel]
  by_cases same : old.deadline = next.deadline
  · cases freeze <;> by_cases included : next.deadline ≠ 0 ∧ next.deadline ≤ cut <;>
      simp [writeQuestion, slotRead, addDeadline, contribution, same, included] <;> simp [BitVec.add_assoc, BitVec.add_right_neg, replace]
  · cases freeze <;> by_cases prior : old.deadline ≠ 0 ∧ old.deadline ≤ cut <;>
      by_cases fresh : next.deadline ≠ 0 ∧ next.deadline ≤ cut <;>
      simp [writeQuestion, slotRead, addDeadline, contribution, same, prior, fresh] <;> simp [BitVec.add_assoc, BitVec.add_right_neg]

private theorem debit_identity (weights : List Nat) : Debit weights weights 0 := by
  induction weights with
  | nil => exact .nil
  | cons w tail ih => simpa using Debit.cons (old := w) (d := 0) (by omega) ih

private theorem remove_one (left right : List Nat) (units : Nat) :
    Debit (left ++ units :: right) (left ++ 0 :: right) units := by
  induction left with
  | nil => simpa using Debit.cons (old := units) (d := units) (by omega) (debit_identity right)
  | cons w tail ih => simpa using Debit.cons (old := w) (d := 0) (by omega) ih

/-- On the successful individual reservation arm, the live units leave
the active book and the writer subtracts the old deadline
entry at all prefix reads. A later write on the frozen state frames the index. -/
theorem individual_reservation (left right : List Nat) (s : Slot) (total : Nat)
    (others : PrefixRead) (read : PrefixRead)
    (atCut : ∀ t, read t = others t + slotRead s t)
    (history : BookHistory total (left ++ s.units :: right)) :
    BookHistory (total - s.units) (left ++ 0 :: right) ∧
    total - s.units + s.units = total ∧
    (∀ t, writeQuestion read s s false true t = others t) ∧
    (∀ next freeze, writeQuestion (writeQuestion read s s false true) s next true freeze =
      writeQuestion read s s false true) := by
  have debit := remove_one left right s.units
  have balance := debit.balance
  have eqSum := history.accounting.1
  refine ⟨history.reduce debit, by omega, ?_, by intros; rfl⟩
  intro t
  rw [funext atCut]
  simpa using writer_read others s s true t

example :
    let prior : Slot := ⟨7, 3⟩
    let later : Slot := ⟨5, 6⟩
    let initial := fun t => 11 + slotRead prior t
    let moved := writeQuestion initial prior later false false
    let cleared := writeQuestion moved later later false true
    (moved 2, moved 3, moved 6) = (11, 11, 16) ∧
    (cleared 3, cleared 6) = (11, 11) := by decide

#print axioms writer_read
#print axioms individual_reservation

end Inv03.FinalityCheckpoint
