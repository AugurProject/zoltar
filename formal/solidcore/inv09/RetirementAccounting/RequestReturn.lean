import Getters

namespace Inv09.RetirementAccounting
open ServiceFrame Service Mutation

/-- Full active weight and retained queued weight, at the same price. -/
def purchaseWeight (r : Roots) (price : Nat) : Nat :=
  eligibleSum price false (rootLeaves r.active) +
  eligibleSum price true (rootLeaves r.current) +
  eligibleSum price true (rootLeaves r.next)

private theorem promotion (r : Roots) (p : Nat) :
    purchaseWeight (promote r) p = purchaseWeight r p := by
  cases r with
  | mk a c n => cases c <;> simp [purchaseWeight, promote, rootLeaves, eligibleSum]

private theorem removedWeight {node leaf before after}
    (edit : QueuedRemoval node leaf before after) (p : Nat) :
    purchaseWeight before p = purchaseWeight after p + leaf.eligible p true := by
  cases edit with
  | current detach repair | next detach repair =>
    have h := eligibleSum_perm detach.perm p true
    rw [repair.leaves] at h
    simp only [eligibleSum, List.map_cons, List.sum_cons] at h
    unfold purchaseWeight eligibleSum
    dsimp only
    omega

private theorem insertedWeight {keys leaf before after}
    (edit : ActiveInsertion keys leaf before after) (p : Nat) :
    purchaseWeight after p = purchaseWeight before p + leaf.eligible p false := by
  obtain ⟨current, next, repair⟩ := edit
  have h := eligibleSum_perm (insertRoot_perm keys leaf before.active) p false
  change eligibleSum p false (rootLeaves (some (insertRoot keys leaf before.active))) = _ at h
  rw [repair.leaves] at h
  simp only [eligibleSum, List.map_cons, List.sum_cons] at h
  unfold purchaseWeight eligibleSum
  rw [current, next]
  omega

private theorem suffixWeight {keys node leaf rep mult rest final boundary price}
    (suffix : ReadySuffix keys node leaf rep mult rest final boundary)
    (healthy : price ≤ leaf.price) (reduced : leaf.retainedCommitment ≤ leaf.commitment)
    (key : leaf.retainedCommitment ≠ 0 → WriterKey mult rep leaf.commitment leaf.price) :
    purchaseWeight final price = purchaseWeight rest price + leaf.retainedCommitment := by
  cases suffix with
  | full zero => simp [zero]
  | retained nz first detach repair cur next priced last =>
    have a := insertedWeight first price
    have d := eligibleSum_perm detach.perm price false
    rw [repair.leaves] at d
    have b := insertedWeight last price
    have hp := final_boundary_healthy (key nz) reduced priced healthy nz
    simp only [eligibleSum, List.map_cons, List.sum_cons] at d
    simp [partialBoundary, Leaf.eligible, Leaf.weight, hp] at b
    unfold purchaseWeight eligibleSum at a b ⊢
    rw [cur, next] at b
    omega

/-- Stale calls skip service, non-Ready calls may promote, and Ready calls
perform the same ordered detach and reinsert edits as standalone service. -/
inductive RequestService (keys : Nat → Nat) (node : Nat) (queued : Leaf)
    (rep mult : Nat) (before : Roots) : Roots → Prop where
  | skipped : RequestService keys node queued rep mult before before
  | promoted : RequestService keys node queued rep mult before (promote before)
  | ready {rest final boundary} :
      QueuedRemoval node queued (promote before) rest →
      ReadySuffix keys node queued rep mult rest final boundary →
      RequestService keys node queued rep mult before final

theorem healthy_request_return {before queued final : Roots} {keys rep mult price target}
    {leaf : Leaf}
    (request : RequestTrees leaf target before.active before.next queued.active queued.next)
    (current : queued.current = before.current)
    (strict : target < leaf.commitment) (healthy : price ≤ leaf.price)
    (key : target ≠ 0 → WriterKey mult rep leaf.commitment leaf.price)
    (service : RequestService keys leaf.id {leaf with retainedCommitment := target} rep mult queued final) :
    purchaseWeight final price + (leaf.commitment - target) = purchaseWeight before price := by
  have a := eligibleSum_perm request.detach price false
  have n := eligibleSum_perm request.insert price true
  simp [eligibleSum, Leaf.eligible, Leaf.weight, healthy] at a n
  have delta : purchaseWeight queued price + (leaf.commitment - target) = purchaseWeight before price := by
    unfold purchaseWeight eligibleSum
    rw [current]
    omega
  suffices same : purchaseWeight final price = purchaseWeight queued price by rw [same]; exact delta
  cases service with
  | skipped => rfl
  | promoted => exact promotion _ _
  | ready removed suffix =>
    have h := removedWeight removed price
    rw [promotion] at h
    simp [Leaf.eligible, Leaf.weight, healthy] at h
    exact (suffixWeight suffix healthy (Nat.le_of_lt strict) key).trans h.symm

private theorem snapshot_weight (s : Catalogue.Snapshot) (price : Nat) :
    ReadyExecution.eligibility s price true = purchaseWeight s.roots price := by
  simp only [ReadyExecution.eligibility, purchaseWeight, rootEligible_eq_sum _ _ s.activeOrdered,
    rootEligible_eq_sum _ _ s.currentOrdered, rootEligible_eq_sum _ _ s.nextOrdered]

theorem request_return_getter {before final : Catalogue.Snapshot} {queued : Roots}
    {mult price target id book entry} {leaf : Leaf} {bypass : Option Tree}
    (detach : Detach (before.nodeOf id) leaf before.roots.active bypass)
    (active : RepairRoot bypass queued.active)
    (next : RepairRoot (some (insertRoot before.positionId
      {leaf with retainedCommitment := target} before.roots.next)) queued.next)
    (current : queued.current = before.roots.current)
    (strict : target < leaf.commitment) (healthy : price ≤ leaf.price)
    (history : WriterHistory.History mult book) (position : book id = some entry)
    (observed : entry.liveWords = some ⟨before.repOf leaf.id, storedWeight before.words false leaf.id,
      before.words leaf.id Source.priceOffset⟩)
    (service : RequestService before.positionId leaf.id {leaf with retainedCommitment := target}
      (before.repOf leaf.id) mult queued final.roots)
    (fits : ReadyExecution.eligibility before price true < Word.limit) :
    let old := ReadyExecution.eligibility before price true
    let returned := ReadyExecution.eligibility final price true
    Nonempty (Catalogue.Query before price true old) ∧
    Nonempty (Catalogue.Query final price true returned) ∧
    returned + (leaf.commitment - target) = old := by
  have request := requestTrees_of_edits before.positionId detach active next
    before.activeOrdered before.nextOrdered
  have activeMember : leaf ∈ rootLeaves before.roots.active :=
    detach.perm.mem_iff.mpr (by simp)
  have member : leaf ∈ before.roots.leaves := by
    simp [Roots.leaves, liveLeaves, activeMember]
  have represented := ReadyRead.selected_rep (snapshot := before) member
  rw [represented.weight_read false, represented.min_read] at observed
  have key := history.incomingKey (leaf := {leaf with id}) position observed
  have delta := healthy_request_return request current strict healthy (fun _ => key) service
  rw [← snapshot_weight, ← snapshot_weight] at delta
  exact ⟨ReadyExecution.eligibility_read _ _ _ fits,
    ReadyExecution.eligibility_read _ _ _ (by omega), delta⟩

end Inv09.RetirementAccounting
