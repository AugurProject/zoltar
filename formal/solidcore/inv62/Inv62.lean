import Inv62Source

namespace Inv62
open Source
open Classical

/-- Receiver fields read from the owner slot, index position and its leaf. -/
structure Position where
  id : Nat
  retired : Prop
  batch : Nat
  commitment : Nat
  target : Nat
  reserved : Nat

def Pending (p : Position) : Prop :=
  p.id ≠ 0 ∧ ¬ p.retired ∧ p.batch ≠ 0 ∧ p.target < p.commitment

noncomputable def reduction (p : Position) : Option Nat :=
  let k := if liveClaim p.retired then p.commitment else 0
  if noRequest p.batch k then some 0 else previewReduction k p.target

noncomputable def settleId (p : Position) : Nat :=
  if newPosition p.id then 0
  else if clearSlot (if liveClaim p.retired then p.commitment else 0) then 0
  else p.id

noncomputable def reinsert (p : Position) : Option Position := do
  let p := if fulfilled p.commitment p.target then { p with batch := 0, target := 0 } else p
  let amount ← if emptyReservation p.batch p.commitment then some 0
               else reserveReduction p.commitment p.target
  pure (if sameReservation p.reserved amount then p else { p with reserved := amount })

/-- Projection of one successful claim slot. On the existing-position path
    the index returns the same ID. The fresh-position arm carries no request.
    Unrelated guards may revert before or after this projection. -/
noncomputable def claim (p : Position) (claimed : Prop) (lots perLot sourceId sourceK freshId : Nat) :
    Option Position := do
  if alreadyClaimed claimed ∨ noFill lots then return p
  let id := settleId p
  let added ← lotCommitment lots perLot
  if ¬ (distinctPositions sourceId id ∧ nonzeroCommitment added ∧
      availableCommitment sourceK added) then none else do
    let _ ← removeCommitment sourceK added
    if newPosition id then
      return ⟨freshId, False, 0, added, 0, 0⟩
    if ¬ liveReceiver p.retired p.commitment then none else do
      let k ← addCommitment p.commitment added
      let r ← if queued p.batch then addTarget p.target added else some p.target
      reinsert { p with id := id, commitment := k, target := r }

private theorem pending_preview (p : Position) (pending : Pending p) :
    reduction p = some (p.commitment - p.target) := by
  rcases pending with ⟨_, live, batch, target⟩
  have positive : p.commitment ≠ 0 := by omega
  simp [reduction, liveClaim, noRequest, previewReduction, sub, live, batch, positive,
    Nat.le_of_lt target]

theorem nonwinning_claim (p : Position) (claimed : Prop) (lots perLot sourceId sourceK freshId : Nat)
    (skip : claimed ∨ lots = 0) :
    claim p claimed lots perLot sourceId sourceK freshId = some p := by
  have branch : alreadyClaimed claimed ∨ noFill lots := skip
  exact ite_eq_left branch

/-- Once a pending receiver reaches a positive fill, the full projected path
    succeeds when its checked source subtraction and receiver total fit.
    The target addition and both before/after request subtractions then fit too. -/
theorem checked_pending_path (p : Position) (lots perLot sourceId sourceK freshId : Nat)
    (pending : Pending p) (filled : lots ≠ 0) (positive : 0 < lots * perLot)
    (different : sourceId ≠ p.id) (available : lots * perLot ≤ sourceK)
    (fits : p.commitment + lots * perLot < limit) :
    ∃ after, claim p False lots perLot sourceId sourceK freshId = some after ∧
      after.id = p.id ∧ after.batch = p.batch ∧ ¬ after.retired ∧
      after.commitment = p.commitment + lots * perLot ∧
      after.target = p.target + lots * perLot ∧
      after.reserved = p.commitment - p.target ∧
      reduction after = reduction p := by
  rcases pending with ⟨id, live, batch, target⟩
  let added := lots * perLot
  have commitment : p.commitment ≠ 0 := by omega
  have productFits : added < limit := by omega
  have lotValue : lotCommitment lots perLot = some added := ite_eq_left productFits
  have addedNonzero : added ≠ 0 := Nat.ne_of_gt positive
  have sourceFits : added ≤ sourceK := available
  have totalFits : p.commitment + added < limit := fits
  have targetFits : p.target + added < limit := by omega
  have staysPending : p.target + added < p.commitment + added := by omega
  have notFulfilled : ¬ p.commitment + added ≤ p.target + added := by omega
  have same : p.commitment + added - (p.target + added) = p.commitment - p.target := by omega
  have before := pending_preview p ⟨id, live, batch, target⟩
  let after : Position :=
    { p with
      commitment := p.commitment + added
      target := p.target + added
      reserved := p.commitment - p.target }
  have afterPending : Pending after := ⟨id, live, batch, staysPending⟩
  have afterPreview := pending_preview after afterPending
  refine ⟨after, ?_, rfl, rfl, live, rfl, rfl, rfl, ?_⟩
  · by_cases unchanged : p.reserved = p.commitment - p.target <;>
      simp [claim, alreadyClaimed, noFill, filled, settleId, newPosition, id, clearSlot,
        liveClaim, live, commitment, distinctPositions, different, nonzeroCommitment, availableCommitment, lotValue,
        addedNonzero, removeCommitment, sub, sourceFits, liveReceiver,
        addCommitment, addTarget, add, totalFits, targetFits, queued, batch, reinsert, fulfilled,
        notFulfilled, emptyReservation, reserveReduction,
        Nat.le_of_lt staysPending, same, sameReservation, unchanged, after]
  · rw [afterPreview, before]
    exact congrArg some same

/-- Successful winning claim into a live pending position. The hypotheses do
    not supply either post-merge write or assume the reservation stays equal. -/
theorem claim_preserves_request (p after : Position) (lots perLot sourceId sourceK freshId : Nat)
    (pending : Pending p) (filled : lots ≠ 0)
    (success : claim p False lots perLot sourceId sourceK freshId = some after) :
    Pending after ∧ after.id = p.id ∧ after.batch = p.batch ∧
      after.commitment = p.commitment + lots * perLot ∧
      after.target = p.target + lots * perLot ∧
      after.reserved = p.commitment - p.target ∧ reduction after = reduction p := by
  obtain ⟨id, live, batch, target⟩ := pending
  have commitment : p.commitment ≠ 0 := by omega
  have gates : 0 < lots * perLot ∧ sourceId ≠ p.id ∧ lots * perLot ≤ sourceK ∧
      p.commitment + lots * perLot < limit := by
    by_contra failure
    push Not at failure
    by_cases prod : lots * perLot < limit
    · by_cases distinct : sourceId = p.id
      · simp [claim, alreadyClaimed, noFill, filled, settleId, newPosition, id, clearSlot,
          liveClaim, live, commitment, lotCommitment, mul, prod, distinctPositions, distinct] at success
      · by_cases positive : lots * perLot = 0
        · have limitPositive : 0 < limit := by omega
          simp [claim, alreadyClaimed, noFill, filled, lotCommitment, mul, limitPositive, nonzeroCommitment, positive] at success
        · by_cases available : lots * perLot ≤ sourceK
          · have noFit : ¬ p.commitment + lots * perLot < limit :=
              Nat.not_lt_of_ge (failure (Nat.pos_of_ne_zero positive) distinct available)
            simp [claim, alreadyClaimed, noFill, filled, settleId, newPosition, id, clearSlot,
              liveClaim, live, commitment, lotCommitment, mul, prod, distinctPositions, distinct,
              nonzeroCommitment, positive, availableCommitment, removeCommitment, sub, available, liveReceiver, addCommitment, add, noFit] at success
          · simp [claim, alreadyClaimed, noFill, filled, settleId, newPosition, id, clearSlot,
              liveClaim, live, commitment, lotCommitment, mul, prod, distinctPositions, distinct,
              availableCommitment, available] at success
    · simp [claim, alreadyClaimed, noFill, filled, lotCommitment, mul, prod] at success
  obtain ⟨positive, different, available, fits⟩ := gates
  obtain ⟨result, path, sameId, sameBatch, liveAfter, total, remaining, reserved, request⟩ :=
    checked_pending_path p lots perLot sourceId sourceK freshId ⟨id, live, batch, target⟩
      filled positive different available fits
  have eq : result = after := Option.some.inj (path.symm.trans success)
  subst after
  exact ⟨⟨by omega, liveAfter, by omega, by omega⟩, sameId, sameBatch, total, remaining, reserved, request⟩

structure Bid where
  claimed : Prop
  lots : Nat
  perLot : Nat
  sourceId : Nat
  sourceK : Nat
  freshId : Nat

noncomputable def claimBatch (p : Position) (bids : List Bid) : Option Position :=
  match bids with
  | [] => some p
  | bid :: tail => do
    let next ← claim p bid.claimed bid.lots bid.perLot bid.sourceId bid.sourceK bid.freshId
    claimBatch next tail

/-- Each slot uses the current receiver and cohort fields. The theorem permits
    arbitrary per-slot inputs, including repeated bids and zero fills. -/
theorem batch_preserves_request (bids : List Bid) (before after : Position)
    (pending : Pending before) (run : claimBatch before bids = some after) :
    Pending after ∧ reduction after = reduction before := by
  induction bids generalizing before with
  | nil =>
    have eq : before = after := Option.some.inj run
    subst after
    exact ⟨pending, rfl⟩
  | cons bid tail ih =>
    cases result : claim before bid.claimed bid.lots bid.perLot bid.sourceId bid.sourceK bid.freshId with
    | none => simp [claimBatch, result] at run
    | some next =>
      have step : Pending next ∧ reduction next = reduction before := by
        by_cases skip : bid.claimed ∨ bid.lots = 0
        · rw [nonwinning_claim _ _ _ _ _ _ _ skip] at result
          have eq := Option.some.inj result
          subst next
          exact ⟨pending, rfl⟩
        · have notClaimed : ¬ bid.claimed := fun h => skip (Or.inl h)
          have filled : bid.lots ≠ 0 := fun h => skip (Or.inr h)
          have isFalse : bid.claimed = False := propext ⟨notClaimed, False.elim⟩
          rw [isFalse] at result
          obtain ⟨nextPending, _, _, _, _, _, unchanged⟩ :=
            claim_preserves_request before next _ _ _ _ _ pending filled result
          exact ⟨nextPending, unchanged⟩
      have tailRun : claimBatch next tail = some after := by simpa [claimBatch, result] using run
      obtain ⟨afterPending, unchanged⟩ := ih next step.1 tailRun
      exact ⟨afterPending, unchanged.trans step.2⟩

#print axioms Inv62.nonwinning_claim
#print axioms Inv62.checked_pending_path
#print axioms Inv62.claim_preserves_request
#print axioms Inv62.batch_preserves_request
end Inv62
