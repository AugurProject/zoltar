import Tree
import Inv10CommittedClaim

namespace Inv10.TreeClock
open Comparison CommittedClaim

def UniqueRows (tree : Tree) : Prop :=
  ∀ a b : Row, a ∈ rows 0 tree → b ∈ rows 0 tree → a.1.id = b.1.id → a = b

theorem touched_after_rekey {tree : Tree} {cohort receiver actual : Row}
    {sourcePath receiverPath : List Bool} {pruned receiverRest : Option Tree}
    {cohortPrice : Nat} {keep : Bool} {after : Tree}
    (unique : UniqueRows tree) (before : receiver ∈ rows 0 tree)
    (distinct : receiver.1.id ≠ cohort.1.id)
    (detach : remove 0 sourcePath tree = some (cohort, pruned))
    (rekey : putBack cohort cohortPrice keep pruned = some after)
    (takeReceiver : remove 0 receiverPath after = some (actual, receiverRest))
    (id : actual.1.id = receiver.1.id) :
    actual = receiver := by
  have found : actual ∈ rows 0 after :=
    (mem_remove _ _ _ _ _ _ takeReceiver).mpr (Or.inl rfl)
  have different : actual.1.id ≠ cohort.1.id := by rwa [id]
  have frame := survivor tree sourcePath cohort actual pruned cohortPrice keep detach different
  rw [rekey] at frame
  exact unique actual receiver (frame.mp found) before id

def receiverRow (ctx : Context) (bidId : Nat) (receiver : Leaf) : Row :=
  (⟨receiver.threshold, (ctx.owners (ctx.auction.bids bidId).bidder).id⟩,
    receiver.clock.observed)

-- The mark may decrease on a fresh distress merge. The tree edits preserve
-- the input to that decision, while the result uses the clock chosen by it.
def finishMerge (ctx : Context) (id : Nat) (receiver : Leaf) (touchedEpoch threshold : Nat)
    (destination : Option Tree) : Tree × Clock :=
  let clock := sourceMergeClock ctx { receiver.clock with observed := touchedEpoch } threshold
  (writeEpoch id clock.observed (insert (⟨threshold, id⟩, touchedEpoch) destination), clock)

theorem committed_reinsertion {ctx : Context} {bidId caller : Nat} {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (destination : Option Tree) :
    let claim := runClaim ctx bidId caller
    let row := receiverRow ctx bidId receiver
    let (result, clock) := finishMerge ctx row.1.id receiver row.2
      claim.receiver.threshold destination
    (⟨claim.receiver.threshold, claim.id⟩, claim.receiver.clock.observed) ∈ rows 0 result ∧
    clock = claim.receiver.clock ∧
    max claim.receiver.clock.observed clock.mutation = effective claim.receiver.clock := by
  obtain ⟨claimId, _, _, claimClock⟩ := merge_frame ctx bidId caller live
  dsimp only [finishMerge, receiverRow]
  rw [claimId, claimClock]
  exact ⟨insert_written _ _ _ _, rfl, rfl⟩

theorem committed_receiving_epoch {ctx : Context} {bidId caller : Nat} {receiver : Leaf}
    {tree after : Tree} {cohort actual : Row} {sourcePath receiverPath : List Bool}
    {pruned receiverRest : Option Tree}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (unique : UniqueRows tree) (before : receiverRow ctx bidId receiver ∈ rows 0 tree)
    (sourceId : cohort.1.id = ctx.cohortId)
    (distinct : (receiverRow ctx bidId receiver).1.id ≠ ctx.cohortId)
    (detach : remove 0 sourcePath tree = some (cohort, pruned))
    (rekey : putBack cohort cohort.1.price
      (decide (0 < (runClaim ctx bidId caller).remaining)) pruned = some after)
    (takeReceiver : remove 0 receiverPath after = some (actual, receiverRest))
    (id : actual.1.id = (receiverRow ctx bidId receiver).1.id) :
    let claim := runClaim ctx bidId caller
    let (result, clock) := finishMerge ctx actual.1.id receiver actual.2
      claim.receiver.threshold receiverRest
    actual.2 = receiver.clock.observed ∧
    (⟨claim.receiver.threshold, claim.id⟩, claim.receiver.clock.observed) ∈ rows 0 result ∧
    clock = claim.receiver.clock ∧
    max claim.receiver.clock.observed clock.mutation = effective claim.receiver.clock := by
  have separate : (receiverRow ctx bidId receiver).1.id ≠ cohort.1.id := by
    rwa [sourceId]
  have read := touched_after_rekey unique before separate detach rekey takeReceiver id
  subst actual
  exact ⟨rfl, committed_reinsertion (caller := caller) live receiverRest⟩

-- A distinct batch is framed by the batch-local root update. In the
-- same-batch case the actual receiver path is taken from the edited root.
theorem distinct_batch (roots : Nat → Option Tree) (batch other : Nat)
    (newRoot : Option Tree) (distinct : other ≠ batch) :
    writeKey roots batch newRoot other = roots other := by
  simp [writeKey, distinct]

theorem touched_in_distinct_batch (roots : Nat → Option Tree) (batch other : Nat)
    (rekeyed : Option Tree) (tree : Tree) (receiver actual : Row) (path : List Bool)
    (rest : Option Tree)
    (distinct : other ≠ batch) (root : roots other = some tree)
    (unique : UniqueRows tree) (pre : receiver ∈ rows 0 tree)
    (takeReceiver : (writeKey roots batch rekeyed other).bind (remove 0 path) =
      some (actual, rest))
    (id : actual.1.id = receiver.1.id) :
    actual = receiver := by
  rw [distinct_batch _ _ _ _ distinct, root] at takeReceiver
  exact unique actual receiver ((mem_remove _ _ _ _ _ _ takeReceiver).mpr (Or.inl rfl)) pre id

#print axioms touched_after_rekey
#print axioms committed_reinsertion
#print axioms touched_in_distinct_batch
#print axioms committed_receiving_epoch
#print axioms distinct_batch

end Inv10.TreeClock
