import DeliverySource
import ClaimOrder

namespace Delivery

open Inv22
abbrev Address := ClaimOrder.Address

/-- The active and retirement trees, including separately retained leaf tags. -/
def pendingAt (forest : List IndexFees.Tree) (id : Nat) : Nat :=
  if id = 0 then 0 else
    ((forest.flatMap (fun tree => IndexFees.book tree 0)).filterMap
      (fun (leaf, fee) => if leaf = id then some fee else none)).sum

structure Account where
  positionId : Nat
  booked : Nat
  paid : Nat

structure Reads where
  forest : List IndexFees.Tree
  accounts : Nat → Account
  cohortId : Nat
  engine : Inv61.Tree
  marked : Path → Prop
  detachedCash : Nat
  detachedLots : Nat
  awarded : Nat → Nat

variable {s : Reads} {book : ClaimOrder.Snapshot} {next : ClaimOrder.State}
variable {receipt : ClaimOrder.Credit}

def Reads.earnings (s : Reads) (owner : Nat) : Earnings :=
  let a := s.accounts owner
  ⟨pendingAt s.forest a.positionId, a.booked, a.paid⟩

def Reads.cohort (s : Reads) : State :=
  ⟨s.engine, pendingAt s.forest s.cohortId, s.detachedCash, s.detachedLots, s.awarded⟩

def Reads.order (s : Reads) : ClaimOrder.State :=
  ⟨s.engine, pendingAt s.forest s.cohortId, s.marked⟩

noncomputable def ownerOf (book : ClaimOrder.Snapshot) (path : Path) : Nat :=
  ((ClaimOrder.bidder book path).map Fin.val).getD 0

def selected (s : Reads) (path : Path) : Nat × Inv61.Tree :=
  ClaimOrder.removeFees (ClaimOrder.effective s.order) path

/-- A receipt produced by the committed engine step identifies the exact
    account and bid, even when the outer transaction was sent by a keeper. -/
theorem committed_operands
    (step : ClaimOrder.Step book s.order next (some receipt)) :
    ownerOf book receipt.path = receipt.owner.val ∧
    0 < Inv61.liveLots s.engine receipt.path ∧
    receipt.amount = (selected s receipt.path).1 ∧
    receipt.amount = preview s.cohort receipt.path ∧
    next.engine = (selected s receipt.path).2 ∧ next.indexFees = 0 ∧ next.marked receipt.path := by
  obtain ⟨known, _, fresh, live, previewEq, marked⟩ :=
    ClaimOrder.epoch_claim ClaimOrder.Prefix.nil step
  obtain ⟨engine, cleared, _⟩ := ClaimOrder.committed_winner_remaining step
  refine ⟨by simp [ownerOf, known], live, ?_, ?_, ?_, cleared, marked⟩
  · cases step
    rfl
  · have nonzero : Inv61.liveLots s.cohort.tree receipt.path ≠ 0 := Nat.ne_of_gt live
    rw [preview, ite_eq_right nonzero]
    exact previewEq
  · simpa [selected, ClaimOrder.remove_projection] using engine

def awardLedger (s : Reads) (receipt : ClaimOrder.Credit) : Ledger :=
  fun owner => if owner = receipt.owner.val then
    let e := s.earnings owner
    ⟨0, e.booked + e.pending + (selected s receipt.path).1, e.paid⟩
  else s.earnings owner

theorem committed_booking
    (step : ClaimOrder.Step book s.order next (some receipt))
    (fits : (s.earnings receipt.owner.val).booked + (s.earnings receipt.owner.val).pending +
      receipt.amount < Inv62.limit) :
    awardLedger s receipt =
      reconcile (ownerOf book) s.cohort s.earnings [.claim receipt.path] ∧
    (do let settled ← Inv22.Source.settleFee (s.earnings receipt.owner.val).booked
          (s.earnings receipt.owner.val).pending
        Inv22.Source.award settled receipt.amount) =
      some (awardLedger s receipt receipt.owner.val).booked ∧
    (awardLedger s receipt receipt.owner.val).pending = 0 ∧
    (awardLedger s receipt receipt.owner.val).paid = (s.earnings receipt.owner.val).paid ∧
    (∀ other, other ≠ receipt.owner.val → awardLedger s receipt other = s.earnings other) := by
  obtain ⟨owner, live, amount, quoted, _, _, _⟩ := committed_operands step
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · funext other
    have nonzero : Inv61.liveLots s.cohort.tree receipt.path ≠ 0 := Nat.ne_of_gt live
    simp [reconcile, posting_claim, nonzero, owner, post, awardLedger, Posting.apply, ← amount, ← quoted]
  · simpa [awardLedger, ← amount, Posting.apply] using
      checked_bid_booking (s.earnings receipt.owner.val) receipt.amount fits
  · simp [awardLedger]
  · simp [awardLedger]
  · intro other different
    simp [awardLedger, different]

/-- Clearing a leaf entitlement after touch works on evaluated tags.
    Index edits preserve the tags of IDs that were not claimed. -/
def afterPending (s : Reads) (winnerSlot id : Nat) : Nat :=
  if id = s.cohortId ∨ id = winnerSlot then 0 else pendingAt s.forest id

theorem pending_frame (s : Reads) (winnerSlot receiverSlot otherSlot : Nat)
    (otherCohort : otherSlot ≠ s.cohortId) (otherWinner : otherSlot ≠ winnerSlot)
    (receiver : receiverSlot = winnerSlot ∨ pendingAt s.forest receiverSlot = 0) :
    afterPending s winnerSlot s.cohortId = 0 ∧
    afterPending s winnerSlot receiverSlot = 0 ∧
    afterPending s winnerSlot otherSlot = pendingAt s.forest otherSlot := by
  refine ⟨by simp [afterPending], ?_, by simp [afterPending, otherCohort, otherWinner]⟩
  rcases receiver with same | fresh
  · simp [afterPending, same]
  · simp [afterPending, fresh]

/-- The source computes the raw winning-prefix fill before looking at the
    removal marker. Only an unremoved node contributes it to the live tree. -/
def rawFill (cut start : Nat) : ClaimOrder.Snapshot → Path → Nat
  | .empty, _ => 0
  | .bid l _ _ lots _ _ _, [] => ClaimOrder.accepted cut (start + ClaimOrder.rawWeight l) lots
  | .bid l _ _ _ _ _ _, false :: path => rawFill cut start l path
  | .bid l r _ lots _ _ _, true :: path => rawFill cut (start + ClaimOrder.rawWeight l + lots) r path

theorem live_fill (cut start : Nat) (book : ClaimOrder.Snapshot) (path : Path)
    (live : 0 < Inv61.liveLots (ClaimOrder.project cut book start) path) :
    Inv61.liveLots (ClaimOrder.project cut book start) path = rawFill cut start book path := by
  induction path generalizing start book with
  | nil =>
    cases book with
    | empty => rfl
    | bid l r owner lots removed pending owned =>
      cases removed <;> simp_all [ClaimOrder.project, Inv61.liveLots, rawFill]
  | cons side tail ih =>
    cases book with
    | empty => rfl
    | bid l r owner lots removed pending owned =>
      cases side <;> simp only [ClaimOrder.project, Inv61.liveLots, rawFill] at live ⊢
      all_goals exact ih _ _ live

theorem committed_projection
    (step : ClaimOrder.Step book s.order next (some receipt))
    (currentBook : s.engine = ClaimOrder.project cut book) :
    let after := claim s.cohort (ownerOf book receipt.path) receipt.path
    after.tree = next.engine ∧ after.indexCash = next.indexFees ∧
    after.detachedLots = s.detachedLots + rawFill cut 0 book receipt.path ∧
    after.awarded receipt.owner.val = s.awarded receipt.owner.val + receipt.amount := by
  obtain ⟨owner, live, amount, _, engine, cleared, _⟩ := committed_operands step
  have fill := live_fill cut 0 book receipt.path (currentBook ▸ live)
  rw [← currentBook] at fill
  simp only [claim, Reads.cohort, ite_eq_right (Nat.ne_of_gt live)]
  refine ⟨?_, cleared.symm, congrArg (s.detachedLots + ·) fill, ?_⟩
  · simpa [selected, ClaimOrder.effective, Reads.order, ClaimOrder.remove_projection] using engine.symm
  · rw [owner, ite_eq_left rfl, amount]
    simp [selected, ClaimOrder.effective, Reads.order, ClaimOrder.remove_projection]

structure Backing where
  remainingLots : Nat
  repPerLot : Nat
  commitmentPerLot : Nat
  cohortRep : Nat
  cohortCommitment : Nat
  ownerRep : Nat
  ownerCommitment : Nat
  ownerFreeRep : Nat
  retirementCash : Nat
  ledgerRepBalance : Nat

/-- Read the result of the owner's index claim. A released amount changes
    free and retirement accounting, and does not change the token balance. -/
structure PositionRead where
  rep : Nat
  commitment : Nat
  retired : Bool
  retiredRepClaimed : Bool

def releasedRep (slot : Nat) (p : PositionRead) : Nat :=
  if slot ≠ 0 ∧ p.retired ∧ !p.retiredRepClaimed then p.rep else 0

def settleBacking (b : Backing) (slot : Nat) (p : PositionRead) : Backing :=
  let release := releasedRep slot p
  { b with ownerRep := if slot = 0 ∨ p.retired then 0 else p.rep
           ownerCommitment := if slot = 0 ∨ p.retired then 0 else p.commitment
           ownerFreeRep := b.ownerFreeRep + release
           retirementCash := b.retirementCash - release }

def deliver (b : Backing) (filled : Nat) : Backing :=
  let rep := filled * b.repPerLot
  let k := filled * b.commitmentPerLot
  { b with remainingLots := b.remainingLots - filled
           cohortRep := b.cohortRep - rep
           cohortCommitment := b.cohortCommitment - k
           ownerRep := b.ownerRep + rep
           ownerCommitment := b.ownerCommitment + k }

def winBacking (s : Reads) (receipt : ClaimOrder.Credit) (b : Backing)
    (position : Nat → PositionRead) : Backing :=
  let slot := (s.accounts receipt.owner.val).positionId
  deliver (settleBacking b slot (position slot)) (Inv61.liveLots s.engine receipt.path)

variable {b : Backing} {position : Nat → PositionRead}

def retirementCovered (cash slot : Nat) (p : PositionRead) : Prop :=
  releasedRep slot p ≤ cash

example : ¬ retirementCovered 4 1 ⟨5, 0, true, false⟩ := by
  simp [retirementCovered, releasedRep]

theorem committed_backing
    (step : ClaimOrder.Step book s.order next (some receipt))
    (wf : WellFormed s.cohort)
    (lotBalance : b.remainingLots = Inv61.weight s.engine)
    (repBalance : b.cohortRep = b.remainingLots * b.repPerLot)
    (covered : let slot := (s.accounts receipt.owner.val).positionId
      retirementCovered b.retirementCash slot (position slot))
    (kBalance : b.cohortCommitment = b.remainingLots * b.commitmentPerLot) :
    let slot := (s.accounts receipt.owner.val).positionId
    let settled := settleBacking b slot (position slot)
    let filled := Inv61.liveLots s.engine receipt.path
    let after := winBacking s receipt b position
    after.remainingLots = Inv61.weight next.engine ∧
    after.cohortRep + filled * b.repPerLot = b.cohortRep ∧
    after.cohortCommitment + filled * b.commitmentPerLot = b.cohortCommitment ∧
    after.ownerRep = settled.ownerRep + filled * b.repPerLot ∧
    after.ownerCommitment = settled.ownerCommitment + filled * b.commitmentPerLot ∧
    after.ledgerRepBalance = b.ledgerRepBalance ∧
    after.ownerFreeRep = b.ownerFreeRep + releasedRep slot (position slot) ∧
    after.retirementCash = b.retirementCash - releasedRep slot (position slot) ∧
    after.retirementCash + after.ownerFreeRep = b.retirementCash + b.ownerFreeRep := by
  dsimp only [retirementCovered] at covered
  obtain ⟨_, live, _, _, engine, _, _⟩ := committed_operands step
  have bound := Inv61.liveLots_le_weight s.engine receipt.path
  have repBound := Nat.mul_le_mul_right b.repPerLot bound
  have kBound := Nat.mul_le_mul_right b.commitmentPerLot bound
  have positive := Nat.lt_of_lt_of_le live bound
  obtain ⟨credited, _⟩ := Inv61.credit_balances s.engine s.cohort.indexCash wf.1 (by omega)
  obtain ⟨_, _, lots⟩ := Inv61.detach_balances (ClaimOrder.effective s.order) receipt.path
    credited (by simpa [ClaimOrder.effective, Reads.order] using live)
  simp only [ClaimOrder.effective, Inv61.weight_credit, Inv61.liveLots_credit, Reads.order] at lots
  simp [winBacking, settleBacking, deliver, lotBalance, repBalance, kBalance,
    engine, selected, ClaimOrder.remove_projection, ClaimOrder.effective, Reads.order]
  omega

theorem checked_delivery_operands
    (lotBalance : b.remainingLots = Inv61.weight s.engine)
    (repFits : b.remainingLots * b.repPerLot < Inv62.limit)
    (kFits : b.remainingLots * b.commitmentPerLot < Inv62.limit)
    (mergeRepFits : (winBacking s receipt b position).ownerRep < Inv62.limit)
    (mergeKFits : (winBacking s receipt b position).ownerCommitment < Inv62.limit) :
    let slot := (s.accounts receipt.owner.val).positionId
    let settled := settleBacking b slot (position slot)
    let filled := Inv61.liveLots s.engine receipt.path
    let after := winBacking s receipt b position
    (do let principal ← Inv22.Source.principal filled b.repPerLot
        Inv22.Source.mergeRep settled.ownerRep principal) = some after.ownerRep ∧
    (do let commitment ← Source.commitment filled b.commitmentPerLot
        Source.mergeCommitment settled.ownerCommitment commitment) = some after.ownerCommitment := by
  have bound : Inv61.liveLots s.engine receipt.path ≤ b.remainingLots :=
    lotBalance ▸ Inv61.liveLots_le_weight s.engine receipt.path
  have r := Nat.lt_of_le_of_lt (Nat.mul_le_mul_right b.repPerLot bound) repFits
  have k := Nat.lt_of_le_of_lt (Nat.mul_le_mul_right b.commitmentPerLot bound) kFits
  simp only [winBacking, deliver, settleBacking] at mergeRepFits mergeKFits
  simp [winBacking, deliver, settleBacking, Inv22.Source.principal, Inv22.Source.mergeRep,
    Source.commitment, Source.mergeCommitment, Inv62.mul, Inv62.add, r, k, mergeRepFits, mergeKFits]

/-- Read-only repetition after any later cohort checkpoints, claims or owner
    operations. The later checkpoints are accounted for by the trace. -/
theorem repeated_claim
    (step : ClaimOrder.Step book s.order next (some receipt))
    (wf : WellFormed s.cohort)
    (trace : Trace (ownerOf book) (claim s.cohort receipt.owner.val receipt.path) events final) :
    next.marked receipt.path ∧
    preview final receipt.path = 0 ∧
    Inv61.liveLots final.tree receipt.path = 0 ∧
    posting (ownerOf book) final (.claim receipt.path) = none ∧
    claim final receipt.owner.val receipt.path = final := by
  obtain ⟨_, _, _, _, _, _, marked⟩ := committed_operands step
  obtain ⟨valid, _, _, gone, _, _, _⟩ := claim_transition s.cohort receipt.owner.val receipt.path wf
  obtain ⟨noPreview, zero⟩ := (history _ _ _ _ trace valid).2.2.2 receipt.path gone
  exact ⟨marked, noPreview, zero, by simp [posting_claim, zero], by simp [claim, zero]⟩

def payout (e : Earnings) : Nat × Earnings :=
  let amount := e.booked + e.pending
  (amount, ⟨0, 0, e.paid + amount⟩)

theorem payout_frame (ledger : Ledger) (authorizer : Nat) :
    post ledger (some (authorizer, .ordinary .payout)) authorizer = (payout (ledger authorizer)).2 ∧
    (∀ other, other ≠ authorizer →
      post ledger (some (authorizer, .ordinary .payout)) other = ledger other) ∧
    payout (payout (ledger authorizer)).2 = (0, (payout (ledger authorizer)).2) := by
  refine ⟨by simp [post, payout, Posting.apply], ?_, by simp [payout]⟩
  intro other different
  simp [post, different]

theorem delivery_budget
    (step : ClaimOrder.Step book s.order next (some receipt))
    (trace : Trace (ownerOf book) (Inv22.step (ownerOf book) s.cohort (.claim receipt.path)) events final)
    (wf : WellFormed s.cohort)
    (unique : owners.Nodup)
    (covers : ∀ event ∈ Event.claim receipt.path :: events, Covers owners (ownerOf book) event)
    (fits : (s.earnings receipt.owner.val).booked + (s.earnings receipt.owner.val).pending +
      receipt.amount < Inv62.limit) (repPerLot commitmentPerLot : Nat) :
    remainingCash final + ledgerTotal owners
      (reconcile (ownerOf book) (Inv22.step (ownerOf book) s.cohort (.claim receipt.path))
        (awardLedger s receipt) events) =
        remainingCash s.cohort + ledgerTotal owners s.earnings +
          (events.map fun event => income event + ordinaryIncome event).sum ∧
    Inv61.weight final.tree * repPerLot + final.detachedLots * repPerLot =
      lots s.cohort * repPerLot ∧
    Inv61.weight final.tree * commitmentPerLot + final.detachedLots * commitmentPerLot =
      lots s.cohort * commitmentPerLot := by
  have permitted : Permitted s.cohort (.claim receipt.path) := trivial
  have whole := Trace.cons permitted trace
  have bookPost := (committed_booking step fits).1
  refine ⟨?_, position_budgets _ _ _ _ whole wf _ _⟩
  have budget := ledger_budget _ _ _ _ _ whole s.earnings unique covers wf
  rw [bookPost]
  simpa only [reconcile, List.map_cons, List.sum_cons, income, ordinaryIncome, Nat.zero_add] using budget

#print axioms committed_operands
#print axioms committed_booking
#print axioms pending_frame
#print axioms live_fill
#print axioms committed_projection
#print axioms checked_delivery_operands
#print axioms committed_backing
#print axioms repeated_claim
#print axioms payout_frame
#print axioms delivery_budget

end Delivery
