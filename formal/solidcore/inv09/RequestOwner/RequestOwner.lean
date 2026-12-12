import RequestReturn
import Dispatch
import Cohorts

namespace Inv09.RequestOwner
open ServiceFrame Service Mutation RetirementAccounting

/-- A reference to the selected node and its actual contribution under the
purchase getter's mode for the cohort where the surviving leaf resides. -/
def contributes (roots : Roots) (node price amount : Nat) : Prop :=
  ∃ leaf, leaf.id = node ∧
    ((leaf ∈ rootLeaves roots.active ∧ leaf.eligible price false = amount) ∨
     ((leaf ∈ rootLeaves roots.current ∨ leaf ∈ rootLeaves roots.next) ∧
       leaf.eligible price true = amount))

private theorem queued_after_promotion {roots : Roots} {leaf : Leaf}
    (member : leaf ∈ rootLeaves roots.next) :
    leaf ∈ rootLeaves (promote roots).current ∨ leaf ∈ rootLeaves (promote roots).next := by
  cases roots with
  | mk a c n => cases c <;> simp_all [promote]

/-- Parked and blocked requests retain their selected leaf in a queued
cohort. Successful immediate partial service puts the repriced leaf with
the same physical node in the active cohort. -/
theorem selected_at_return {rep mult price target : Nat} {leaf : Leaf}
    {before queued final : Roots}
    (positionId : Nat → Nat)
    (request : RequestTrees leaf target before.active before.next queued.active queued.next)
    (positive : 0 < target) (strict : target < leaf.commitment) (healthy : price ≤ leaf.price)
    (key : WriterKey mult rep leaf.commitment leaf.price)
    (service : RequestService positionId leaf.id {leaf with retainedCommitment := target} rep mult queued final) :
    contributes final leaf.id price target := by
  let pending := {leaf with retainedCommitment := target}
  have listed : pending ∈ rootLeaves queued.next := request.insert.mem_iff.mpr (by simp [pending])
  have weight : pending.eligible price true = target := by simp [pending, Leaf.eligible, Leaf.weight, healthy]
  cases service with
  | skipped => exact ⟨pending, rfl, Or.inr ⟨Or.inr listed, weight⟩⟩
  | promoted => exact ⟨pending, rfl, Or.inr ⟨queued_after_promotion listed, weight⟩⟩
  | ready removed suffix =>
    cases suffix with
    | full zero => exact False.elim ((Nat.ne_of_gt positive) zero)
    | @retained _ detached _ _ newPrice nz _ _ _ _ _ priced last =>
      obtain ⟨_, _, repaired⟩ := last
      have present := (insertRoot_perm positionId (partialBoundary pending newPrice) detached.active).mem_iff.mpr
        (by simp : partialBoundary pending newPrice ∈ partialBoundary pending newPrice :: rootLeaves detached.active)
      have repriced := final_boundary_healthy (leaf := pending) key (Nat.le_of_lt strict) priced healthy nz
      exact ⟨partialBoundary pending newPrice, rfl, Or.inl ⟨repaired.leaves ▸ present, by
        simp [partialBoundary, pending, Leaf.eligible, Leaf.weight, repriced]⟩⟩

/-- Execute the actual cursor on the owner's final leaf with the mode used
for that cohort by eligibleActiveCommitment. The positive target is the
original uint256 call argument. -/
theorem contributes.cursor {s : Catalogue.Snapshot} {node price target : Nat}
    (contribution : contributes s.roots node price target)
    (positive : 0 < target) (word : target < Word.limit) :
    ∃ mode leaf, leaf.id = node ∧
      (if mode then leaf ∈ rootLeaves s.roots.current ∨ leaf ∈ rootLeaves s.roots.next
       else leaf ∈ rootLeaves s.roots.active) ∧
      cursorQuery s.words price mode 1 node 0 = some target := by
  obtain ⟨leaf, rfl, place⟩ := contribution
  have member : leaf ∈ s.roots.leaves := by
    rcases place with ⟨active, _⟩ | ⟨queued, _⟩ <;> simp_all [Roots.leaves, liveLeaves]
  have represented := ReadyRead.selected_rep (snapshot := s) member
  have nonzero : leaf.id ≠ 0 := by cases represented; assumption
  have run (mode : Bool) (value : leaf.eligible price mode = target) :
      cursorQuery s.words price mode 1 leaf.id 0 = some target := by
    have accepted : price ≤ leaf.price := by
      by_cases accept : price ≤ leaf.price
      · exact accept
      · simp [Leaf.eligible, accept] at value
        omega
    have weight : leaf.weight mode = target := by simpa [Leaf.eligible, accepted] using value
    have key : s.words leaf.id Source.priceOffset = leaf.price := represented.min_read
    have stored : storedWeight s.words mode leaf.id = target := (represented.weight_read mode).trans weight
    cases mode <;> simp_all [cursorQuery, Word.add, Nat.ne_of_gt positive]
  rcases place with ⟨active, amount⟩ | ⟨queued, amount⟩
  · exact ⟨false, leaf, rfl, active, run false amount⟩
  · exact ⟨true, leaf, rfl, queued, run true amount⟩

/-- The caller supplies tree edits only when the executed Ready branch
performs them. A skipped or blocked execution has a determined final root. -/
def serviceReturn (stage : Stage) (keys : Nat → Nat) (leaf : Leaf)
    (rep mult : Nat) (queued promoted final : Roots) : Prop :=
  match stage with
  | .skipped => final = queued
  | .promoted => final = promoted
  | .ready => ∃ rest boundary, QueuedRemoval leaf.id leaf promoted rest ∧
      ReadySuffix keys leaf.id leaf rep mult rest final boundary

def requestStatus (cohorts : Cohorts) (id : Nat) (leaf : Leaf) (imports : Bool)
    (full demand ahead price target : Nat) : Status :=
  previewStatus imports (cohorts.batch id) leaf.commitment full demand ahead
    leaf.price price (leaf.commitment - target)

theorem healthy_partial_return {before final : Roots} {leaf : Leaf}
    {keys : Nat → Nat} {timestamp expiry rep mult price demand ahead target full : Nat}
    {imports : Bool} {words : NodeWords} {cohorts : Cohorts} (tree : Nat → Tree)
    (history : CohortHistory cohorts)
    (request : RequestTrees leaf target before.active before.next
      (cohorts.project tree).active (cohorts.project tree).next)
    (current : (cohorts.project tree).current = before.current)
    (positive : 0 < target) (strict : target < leaf.commitment) (healthy : price ≤ leaf.price)
    (key : WriterKey mult rep leaf.commitment leaf.price)
    (read : dispatch (keys leaf.id) timestamp expiry
      (requestStatus cohorts (keys leaf.id) leaf imports full demand ahead price target) = .ready →
      FullRead words price (cohorts.project tree).active (cohorts.project tree).current
        (cohorts.project tree).next full)
    (call : serviceReturn (dispatch (keys leaf.id) timestamp expiry
      (requestStatus cohorts (keys leaf.id) leaf imports full demand ahead price target))
      keys {leaf with retainedCommitment := target} rep mult
        (cohorts.project tree) (cohorts.advance.project tree) final) :
    let status := requestStatus cohorts (keys leaf.id) leaf imports full demand ahead price target
    purchaseWeight final price + (leaf.commitment - target) = purchaseWeight before price ∧
    contributes final leaf.id price target ∧
    (dispatch (keys leaf.id) timestamp expiry status = .ready → demand ≤ eligibleSum price false final.leaves) := by
  let queued := cohorts.project tree
  let pending := {leaf with retainedCommitment := target}
  let status := requestStatus cohorts (keys leaf.id) leaf imports full demand ahead price target
  change serviceReturn (dispatch (keys leaf.id) timestamp expiry status) keys pending rep mult
    queued (cohorts.advance.project tree) final at call
  rw [promote_project history tree] at call
  have service : RequestService keys leaf.id pending rep mult queued final := by
    cases stage : dispatch (keys leaf.id) timestamp expiry status with
    | skipped => rw [stage] at call; exact call ▸ .skipped
    | promoted => rw [stage] at call; exact call ▸ .promoted
    | ready => rw [stage] at call; obtain ⟨_, _, removed, suffix⟩ := call; exact .ready removed suffix
  refine ⟨healthy_request_return request current strict healthy (fun _ => key) service,
    selected_at_return keys request positive strict healthy key service, ?_⟩
  intro ready
  change dispatch (keys leaf.id) timestamp expiry status = .ready at ready
  rw [ready] at call
  obtain ⟨_, _, removed, suffix⟩ := call
  have perm := removed.frame.2
  rw [promote_leaves] at perm
  exact successful_service_preserves_demand (read ready) perm (fun _ _ => key)
    (ite_eq_left (Nat.le_of_lt strict) : Word.sub leaf.commitment target = some (leaf.commitment - target))
    (dispatch_ready ready) suffix.finalTree.1

end Inv09.RequestOwner
