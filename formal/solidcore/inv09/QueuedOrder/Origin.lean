import Std

namespace Inv09.QueuedOrder

structure Index where
  lastId : Nat
  watermark : Nat
  batch : Nat → Nat
  key : Nat → Nat

def fresh : Index := ⟨0, 0, fun _ => 0, fun _ => 0⟩

def setWord (words : Nat → Nat) (id value : Nat) : Nat → Nat :=
  fun other => if other = id then value else words other

def setBatch (s : Index) (id batch : Nat) : Index :=
  { s with batch := setWord s.batch id batch }

def writeOrder (s : Index) (id key watermark : Nat) : Index :=
  { s with key := setWord s.key id key, watermark }

def assignNext (s : Index) (id : Nat) : Index :=
  writeOrder s id (s.watermark + 1) (s.watermark + 1)

def create (s : Index) (batch supplied : Nat) : Index :=
  let id := s.lastId + 1
  let inserted := setBatch { s with lastId := id } id batch
  if batch = 0 then inserted
  else if supplied = 0 then assignNext inserted id
  else writeOrder inserted id supplied (max inserted.watermark supplied)

def CreateRoom (s : Index) (batch supplied : Nat) : Prop :=
  s.lastId + 1 < 2 ^ 96 ∧ supplied < 2 ^ 64 ∧
    (batch ≠ 0 → supplied = 0 → s.watermark + 1 < 2 ^ 64)

def reinsert (s : Index) (id commitment retained : Nat) : Index :=
  if retained ≠ 0 ∧ commitment ≤ retained then setBatch s id 0 else s

/-- Request, create and the queued receiver reset are complete successful
index calls. Intermediate writes before assignment are absent at this boundary. -/
inductive IndexCall : Index → Index → Prop where
  | createActive {s} : CreateRoom s 0 0 → IndexCall s (create s 0 0)
  | importPosition {s batch supplied} : CreateRoom s batch supplied →
      IndexCall s (create s batch supplied)
  | requestRetirement {s id nextBatch} : s.watermark + 1 < 2 ^ 64 →
      IndexCall s (assignNext (setBatch s id nextBatch) id)
  | split {s id commitment retained} : CreateRoom (reinsert s id commitment retained) (s.batch id) 0 →
      IndexCall s (create (reinsert s id commitment retained) (s.batch id) 0)
  | transferTo {s source receiver sourceK sourceRetained receiverK receiverRetained}
      : (s.batch receiver ≠ 0 → s.watermark + 1 < 2 ^ 64) →
      IndexCall s
        (reinsert (reinsert (if s.batch receiver = 0 then s else assignNext s receiver)
          source sourceK sourceRetained) receiver receiverK receiverRetained)
  | replace {s id commitment retained} : IndexCall s (reinsert s id commitment retained)
  | retireResidual {s id target} : IndexCall s (reinsert s id target target)
  | moveNew {s cohort commitment retained} :
      CreateRoom (reinsert s cohort commitment retained) 0 0 →
      IndexCall s (create (reinsert s cohort commitment retained) 0 0)
  | moveExisting {s cohort receiver cohortK cohortRetained receiverK receiverRetained} :
      IndexCall s (reinsert (reinsert s cohort cohortK cohortRetained)
        receiver receiverK receiverRetained)
  | frame {s t} : t.batch = s.batch → t.key = s.key →
      t.lastId = s.lastId → t.watermark = s.watermark → IndexCall s t

def Ordered (s : Index) : Prop := ∀ id, s.batch id ≠ 0 → 0 < s.key id

theorem fresh_ordered : Ordered fresh := by
  intro id queued
  exact (queued rfl).elim

theorem assignNext_readback (s : Index) (id : Nat) (room : s.watermark + 1 < 2 ^ 64) :
    (assignNext s id).key id = (assignNext s id).watermark ∧
      0 < (assignNext s id).key id ∧ (assignNext s id).key id < 2 ^ 64 := by
  simp [assignNext, writeOrder, setWord, room]

theorem create_readback (s : Index) (batch supplied : Nat) :
    (create s batch supplied).lastId = s.lastId + 1 ∧
      (create s batch supplied).batch (s.lastId + 1) = batch ∧
      (batch ≠ 0 → (create s batch supplied).key (s.lastId + 1) =
        if supplied = 0 then s.watermark + 1 else supplied) := by
  by_cases active : batch = 0 <;> by_cases fallback : supplied = 0 <;>
    simp [create, setBatch, setWord, assignNext, writeOrder, active, fallback]

theorem create_fallback_readback (s : Index) (batch : Nat) (queued : batch ≠ 0)
    (room : CreateRoom s batch 0) :
    (create s batch 0).key (s.lastId + 1) = s.watermark + 1 ∧
      0 < (create s batch 0).key (s.lastId + 1) ∧
      (create s batch 0).key (s.lastId + 1) < 2 ^ 64 := by
  rw [(create_readback s batch 0).2.2 queued, ite_eq_left rfl]
  exact ⟨rfl, Nat.succ_pos _, room.2.2 queued rfl⟩

theorem Ordered.afterOrder {s : Index} (h : Ordered s) (id key watermark : Nat)
    (positive : 0 < key) : Ordered (writeOrder s id key watermark) := by
  intro other queued
  by_cases same : other = id
  · simpa [writeOrder, setWord, same] using positive
  · simpa [writeOrder, setWord, same] using h other queued

theorem Ordered.afterReinsert {s : Index} (h : Ordered s) (id commitment retained : Nat) :
    Ordered (reinsert s id commitment retained) := by
  intro other queued
  by_cases clear : retained ≠ 0 ∧ commitment ≤ retained
  · simp only [reinsert, ite_eq_left clear] at queued ⊢
    by_cases same : other = id
    · simp [setBatch, setWord, same] at queued
    · exact h other (by simpa [setBatch, setWord, same] using queued)
  · simpa only [reinsert, ite_eq_right clear] using
      h other (by simpa only [reinsert, ite_eq_right clear] using queued)

theorem Ordered.afterCreate {s : Index} (h : Ordered s) (batch supplied : Nat)
    (room : CreateRoom s batch supplied) :
    Ordered (create s batch supplied) := by
  intro other queued
  by_cases same : other = s.lastId + 1
  · subst other
    have read := create_readback s batch supplied
    rw [read.2.1] at queued
    by_cases zero : supplied = 0
    · subst supplied
      exact (create_fallback_readback s batch queued room).2.1
    · rw [read.2.2 queued, ite_eq_right zero]
      exact Nat.pos_of_ne_zero zero
  · have oldBatch : (create s batch supplied).batch other = s.batch other := by
      by_cases active : batch = 0 <;> by_cases fallback : supplied = 0 <;>
        simp [create, setBatch, setWord, assignNext, writeOrder, active, fallback, same]
    have oldKey : (create s batch supplied).key other = s.key other := by
      by_cases active : batch = 0 <;> by_cases fallback : supplied = 0 <;>
        simp [create, setBatch, setWord, assignNext, writeOrder, active, fallback, same]
    rw [oldBatch] at queued
    rw [oldKey]
    exact h other queued

theorem IndexCall.ordered {s t} (step : IndexCall s t) (h : Ordered s) : Ordered t := by
  cases step with
  | createActive room | importPosition room => exact h.afterCreate _ _ room
  | requestRetirement room =>
    intro other queued
    rename_i id batch
    by_cases same : other = id
    · subst other
      exact (assignNext_readback _ _ room).2.1
    · simpa [assignNext, writeOrder, setBatch, setWord, same] using
        h other (by simpa [assignNext, writeOrder, setBatch, setWord, same] using queued)
  | split room | moveNew room => exact (h.afterReinsert _ _ _).afterCreate _ _ room
  | transferTo room =>
    rename_i source receiver sourceK sourceRetained receiverK receiverRetained
    apply Ordered.afterReinsert
    apply Ordered.afterReinsert
    split
    · exact h
    · rename_i queued
      apply h.afterOrder
      simpa only [assignNext, writeOrder, setWord, ite_eq_left rfl] using! (assignNext_readback s receiver (room queued)).2.1
  | replace | retireResidual => exact h.afterReinsert _ _ _
  | moveExisting => exact (h.afterReinsert _ _ _).afterReinsert _ _ _
  | frame batches keys _ _ => intro id; rw [batches, keys]; exact h id

/-- A successful public call projects its index calls in execution order.
For example a takeover can cure, split or transfer, then replace the receiver. -/
inductive Completed : Index → Index → Prop where
  | empty (s) : Completed s s
  | next {s t u} : Completed s t → IndexCall t u → Completed s u

theorem Completed.ordered {s t} (calls : Completed s t) (h : Ordered s) : Ordered t := by
  induction calls with
  | empty => exact h
  | next _ step ih => exact step.ordered ih

/-- Reverted outer calls contribute only the original boundary state. -/
inductive Reachable : Index → Prop where
  | freshIndex : Reachable fresh
  | success {s t} : Reachable s → Completed s t → Reachable t
  | rollback {s} : Reachable s → Reachable s

theorem Reachable.ordered {s} (h : Reachable s) : Ordered s := by
  induction h with
  | freshIndex => exact fresh_ordered
  | success _ calls ih => exact calls.ordered ih
  | rollback _ ih => exact ih

#print axioms assignNext_readback
#print axioms create_readback
#print axioms create_fallback_readback
#print axioms Reachable.ordered

end Inv09.QueuedOrder
