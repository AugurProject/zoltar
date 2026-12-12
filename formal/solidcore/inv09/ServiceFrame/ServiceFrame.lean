import Frame
import ServiceCompletion

namespace Inv09.ServiceFrame

open Mutation Service

structure Roots where
  active : Option Tree
  current : Option Tree
  next : Option Tree

def Roots.leaves (r : Roots) : List Leaf :=
  liveLeaves r.active r.current r.next

/-- On normal promotion, the fresh successor batch has an empty root. -/
def promote (r : Roots) : Roots :=
  match r.current with
  | some _ => r
  | none => ⟨r.active, r.next, none⟩

theorem promote_leaves (r : Roots) : (promote r).leaves = r.leaves := by
  cases r with
  | mk active current next =>
    cases current <;> simp [promote, Roots.leaves, liveLeaves, rootLeaves]

/-- After promotion a Ready position can be in either queued cohort. -/
inductive QueuedRemoval (node : Nat) (leaf : Leaf) : Roots → Roots → Prop where
  | current {active current next bypass repaired} :
      Detach node leaf current bypass →
      RepairRoot bypass repaired →
      QueuedRemoval node leaf ⟨active, current, next⟩ ⟨active, repaired, next⟩
  | next {active current next bypass repaired} :
      Detach node leaf next bypass →
      RepairRoot bypass repaired →
      QueuedRemoval node leaf ⟨active, current, next⟩ ⟨active, current, repaired⟩

theorem QueuedRemoval.frame {node leaf before after}
    (edit : QueuedRemoval node leaf before after) :
    leaf.id = node ∧ before.leaves.Perm (leaf :: after.leaves) := by
  cases edit with
  | current detach repair =>
    refine ⟨detach.selected, ?_⟩
    simp only [Roots.leaves, liveLeaves, ← repair.leaves]
    exact ((detach.perm.append_left _).append_right _).trans
      (List.perm_middle.append_right _)
  | next detach repair =>
    refine ⟨detach.selected, ?_⟩
    simp only [Roots.leaves, liveLeaves, ← repair.leaves]
    exact (detach.perm.append_left _).trans List.perm_middle

def ActiveInsertion (positionId : Nat → Nat) (leaf : Leaf)
    (before after : Roots) : Prop :=
  after.current = before.current ∧ after.next = before.next ∧
  RepairRoot (some (insertRoot positionId leaf before.active)) after.active

theorem ActiveInsertion.frame {positionId leaf before after}
    (edit : ActiveInsertion positionId leaf before after) :
    after.leaves.Perm (leaf :: before.leaves) := by
  obtain ⟨current, next, repair⟩ := edit
  simp only [Roots.leaves, liveLeaves, current, next, ← repair.leaves]
  exact ((insertRoot_perm positionId leaf before.active).append_right _).append_right _

/-- Installing the nonzero target as commitment causes reinsertion to clear
retained commitment and move the position into active, with its old price. -/
def interimBoundary (leaf : Leaf) : Leaf := partialBoundary leaf leaf.price

/-- The ledger reads the interim boundary by the original position ID. Its
replacement detaches that active leaf and puts it back with the new price. -/
inductive ReadySuffix (positionId : Nat → Nat) (node : Nat) (leaf : Leaf)
    (rep multiplier : Nat) (rest : Roots) : Roots → Nat → Prop where
  | full : leaf.retainedCommitment = 0 →
      ReadySuffix positionId node leaf rep multiplier rest rest 0
  | retained {interim detached final : Roots} {bypass : Option Tree} {price : Nat}
      (nonzero : leaf.retainedCommitment ≠ 0)
      (reinsert : ActiveInsertion positionId (interimBoundary leaf) rest interim)
      (detach : Detach node (interimBoundary leaf) interim.active bypass)
      (repair : RepairRoot bypass detached.active)
      (sameCurrent : detached.current = interim.current)
      (sameNext : detached.next = interim.next)
      (priced : checkedBoundaryPrice rep leaf.retainedCommitment multiplier = some price)
      (reinsertPriced : ActiveInsertion positionId (partialBoundary leaf price) detached final) :
      ReadySuffix positionId node leaf rep multiplier rest final (positionId node)

theorem ReadySuffix.finalTree {positionId node leaf rep multiplier rest after boundary}
    (suffix : ReadySuffix positionId node leaf rep multiplier rest after boundary) :
    FinalTree leaf rep multiplier rest.leaves after.leaves ∧
    (boundary = 0 ∧ leaf.retainedCommitment = 0 ∨
      boundary = positionId node ∧ leaf.retainedCommitment ≠ 0) := by
  cases suffix with
  | full zero => exact ⟨.full zero (.refl _), Or.inl ⟨rfl, zero⟩⟩
  | @retained interim detached final bypass price nonzero reinsert detach repair current next priced reinsertPriced =>
    have interimFrame : interim.leaves.Perm (interimBoundary leaf :: detached.leaves) := by
      simp only [Roots.leaves, liveLeaves, current, next, ← repair.leaves]
      exact (detach.perm.append_right _).append_right _
    have restored := List.Perm.cons_inv (interimFrame.symm.trans reinsert.frame)
    exact ⟨.retained nonzero priced (reinsertPriced.frame.trans (restored.cons _)),
      Or.inr ⟨rfl, nonzero⟩⟩

/-- The decoded tree edits in one normal Ready execution. The public position
ID and the leaf map key are separate storage values. -/
structure ReadyEdit (positionId : Nat → Nat) (id node : Nat) (leaf : Leaf)
    (rep multiplier : Nat) (before after : Roots) (boundary : Nat) where
  position : positionId node = id
  nonzero : id ≠ 0
  rest : Roots
  removed : QueuedRemoval node leaf (promote before) rest
  suffix : ReadySuffix positionId node leaf rep multiplier rest after boundary

theorem ReadyEdit.frame {positionId id node leaf rep multiplier before after boundary}
    (edit : ReadyEdit positionId id node leaf rep multiplier before after boundary) :
    positionId leaf.id = id ∧ before.leaves.Perm (leaf :: edit.rest.leaves) ∧
    FinalTree leaf rep multiplier edit.rest.leaves after.leaves ∧
    (boundary = 0 ∧ leaf.retainedCommitment = 0 ∨
      boundary = id ∧ leaf.retainedCommitment ≠ 0) := by
  obtain ⟨selected, listed⟩ := edit.removed.frame
  rw [promote_leaves] at listed
  obtain ⟨final, branch⟩ := edit.suffix.finalTree
  exact ⟨(congrArg positionId selected).trans edit.position, listed, final,
    by simpa only [edit.position] using branch⟩

/-- Filtering by the original position ID leaves the same multiset of
complete leaf records at every other position. -/
theorem ReadyEdit.unchanged_others {positionId id node leaf rep multiplier before after boundary}
    (edit : ReadyEdit positionId id node leaf rep multiplier before after boundary) :
    (after.leaves.filter (fun entry => positionId entry.id != id)).Perm
      (before.leaves.filter (fun entry => positionId entry.id != id)) := by
  obtain ⟨selected, listed, final, _⟩ := edit.frame
  let other (entry : Leaf) := positionId entry.id != id
  have remaining : (before.leaves.filter other).Perm (edit.rest.leaves.filter other) := by
    simpa [other, selected] using listed.filter other
  apply List.Perm.trans _ remaining.symm
  cases final with
  | full _ leaves => exact leaves.filter other
  | retained _ _ leaves =>
    simpa [other, partialBoundary, selected] using leaves.filter other

theorem ready_service_preserves_demand
    {positionId id node leaf rep multiplier before after boundary}
    {words imports batch healthy demand ahead accepted reduction}
    (edit : ReadyEdit positionId id node leaf rep multiplier before after boundary)
    (read : FullRead words accepted before.active before.current before.next healthy)
    (key : accepted ≤ leaf.price → leaf.retainedCommitment ≠ 0 →
      WriterKey multiplier rep leaf.commitment leaf.price)
    (subtracted : Word.sub leaf.commitment leaf.retainedCommitment = some reduction)
    (ready : previewStatus imports batch leaf.commitment healthy demand ahead leaf.price accepted
      reduction = .ready) :
    demand ≤ eligibleSum accepted false after.leaves := by
  obtain ⟨_, listed, final, _⟩ := edit.frame
  exact successful_service_preserves_demand read listed key subtracted ready final

end Inv09.ServiceFrame
