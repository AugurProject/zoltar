import Inv54CommittedHistory

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv54.CommittedHistory.Examples

open Inv51.Storage
open Inv18.CommittedClose
open Inv18.PublicView (Clearing readScalars)
open Inv54.Finalization (markFinalized writeClearing position)

private def deadline := Inv20.deadline 1
private def delayed := Inv20.earliest 1

private def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

open Inv51 Inv54 Inv54.Lifecycle Inv18.PublicHistory
open Inv18.Eligible (MatchesTerms)
open Inv54.Finalization (MappingApart changedCells)

private def terms : Inv54.Lifecycle.Terms := ⟨deadline, 100, 1, 100, 21, 20⟩
private def auction : AuctionBinding := ⟨20, 21, 22, 23, 21⟩
private def forkTime : ForkTimeReads := fun occurrence _ _ =>
  if occurrence = 3 then BitVec.ofNat 256 delayed else 0
private def blockTime : BlockTimes := fun occurrence =>
  match occurrence with
  | 0 => deadline - 2
  | 1 => deadline - 1
  | 2 => deadline + 1
  | _ => delayed + 1

private def memory (phase : Nat) : Memory := fun address =>
  BitVec.ofNat 256 (match address.toNat with
    | 0 => deadline
    | 1 | 3 => 100
    | 2 => 1
    | 4 => 84
    | 5 => 21
    | 6 => 100 * min phase 2
    | 7 => if phase ≥ 3 then 100 else 0
    | 8 => min phase 2
    | 18 => if phase = 0 then 0 else 1
    | 108 => if phase = 0 then 0 else 9 + (if phase ≥ 3 then 2^160 else 0)
    | 109 => if phase ≥ 1 then 1 else 0
    | 110 => if phase ≥ 1 then 84 else 0
    | 112 => if phase ≥ 2 then 2 else 0
    | 113 => min phase 2
    | 116 => if phase ≥ 2 then 11 else 0
    | 117 => if phase ≥ 2 then 1 else 0
    | 118 => if phase ≥ 2 then 42 else 0
    | 121 => if phase ≥ 2 then 1 else 0
    | _ => 0)

private def firstTree : Tree := .node 1 84 1 .empty .empty
private def finalTree : Tree := .node 1 84 1 (.node 2 42 1 .empty .empty) .empty
private def first : Inv51.Auction := ⟨1, encode firstTree⟩
private def book : Inv51.Auction := ⟨2, encode finalTree⟩
private def payout : RefundPayout := ⟨2, 1, 10, 100⟩
private def paid : CommittedRefunds := fun binding record =>
  binding = auction ∧ record = payout ∧ blockTime record.occurrence > deadline

private theorem matching (phase : Nat) : MatchesTerms terms (memory phase) :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

private theorem cellAddress (id : Id) (slot : Nat) (small : slot < 3) :
    (bidCell base id slot).toNat = 100 + 8 * id.toNat + slot ∧
    (nodeCell base id slot).toNat = 100 + 8 * id.toNat + 4 + slot := by
  have bound := id.isLt
  have extendFits : id.toNat < 2^256 := by omega
  have fits : 100 + 8 * id.toNat + 4 + slot < 2^256 := by omega
  simp [bidCell, nodeCell, base, bidsSlot, nodesSlot, BitVec.toNat_add,
    BitVec.toNat_ofNat, Nat.mod_eq_of_lt extendFits,
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat < 2^256),
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat + slot < 2^256),
    Nat.mod_eq_of_lt (by omega : 100 + 8 * id.toNat + 4 < 2^256),
    Nat.mod_eq_of_lt (by omega : slot < 2^256), Nat.mod_eq_of_lt fits]

private theorem apart : MappingApart base := by
  constructor <;> intro id slot small cell
  · have address := (cellAddress id slot small).2
    simp [changedCells, ← BitVec.toNat_inj] at cell
    omega
  · have address := (cellAddress id slot small).1
    simp [changedCells, ← BitVec.toNat_inj] at cell
    omega

private theorem submissionFrame (phase : Nat) (id : Id)
    (step : (phase = 0 ∧ id = 1) ∨ (phase = 1 ∧ id = 2)) :
    ∀ other, other ≠ id → memory (phase + 1) (bidCell base other 0) = memory phase (bidCell base other 0) := by
  intro other distinct
  have key : other.toNat ≠ id.toNat := fun same => distinct (BitVec.toNat_inj.mp same)
  have address := (cellAddress other 0 (by decide)).1
  rcases step with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;>
    (first | change other.toNat ≠ 1 at key | change other.toNat ≠ 2 at key) <;>
    simp only [memory] <;> split <;> first | rfl | omega

private theorem firstSubmission :
    Submission base (memory 0) (memory 1) genesis first 9 (blockTime 0) 1 84 100 1
      ⟨1, 100, ⟨9, false, false, 1, 84⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrame 0 1 (Or.inl ⟨rfl, rfl⟩) other distinct]

private theorem secondSubmission :
    Submission base (memory 1) (memory 2) first book 11 (blockTime 1) 1 42 200 2
      ⟨2, 200, ⟨11, false, false, 1, 42⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrame 1 2 (Or.inr ⟨rfl, rfl⟩) other distinct]

private theorem refundPayment :
    Payment auction base paid 2 (memory 2) (memory 3) 1 9 10 ⟨100, 100⟩ := by
  refine ⟨rfl, rfl, rfl, ⟨rfl, rfl, by decide⟩, rfl, ?_, ?_⟩
  · intro other
    have address := (cellAddress other 0 (by decide)).1
    simp only [readBid, bidField, ownerField, memory]
    split <;> first | rfl | omega
  · intro other distinct
    have key : other.toNat ≠ 1 := fun same => distinct (BitVec.toNat_inj.mp same)
    have address := (cellAddress other 0 (by decide)).1
    simp only [readBid, bidField, settledField, memory]
    split <;> first | rfl | omega

private theorem started : Trace terms auction base forkTime paid 0 (memory 0) genesis [] :=
  .start ⟨⟨rfl, rfl⟩, rfl, matching 0, rfl, rfl⟩

private theorem firstSnapshot : Snapshot terms base (memory 1) first :=
  ⟨by
    rw [first, (encoded_metadata _).1]
    simp only [firstTree, Inv54.BidPrefix.Represents]
    decide, rfl, matching 1, rfl, rfl⟩

private theorem laterSnapshot (phase : Nat) (atBook : phase = 2 ∨ phase = 3) :
    Snapshot terms base (memory phase) book := by
  have finalTreeRep (phase : Nat) (atBook : phase = 2 ∨ phase = 3) :
      Inv54.BidPrefix.Represents base (memory phase) (Inv54.BidPrefix.rootId (memory phase))
        book.root.erase := by
    rw [book, (encoded_metadata _).1]
    simp only [finalTree, Inv54.BidPrefix.Represents]
    rcases atBook with rfl | rfl <;> decide
  rcases atBook with rfl | rfl
  · exact ⟨finalTreeRep 2 (Or.inl rfl), rfl, matching 2, rfl, rfl⟩
  · exact ⟨finalTreeRep 3 (Or.inr rfl), rfl, matching 3, rfl, rfl⟩

private def call : EngineCall := ⟨1, 63, blockTime 3⟩
private def clearing : Clearing := ⟨63, 1, 100, 63, true⟩
private def after : Memory := fun address =>
  if address = 7 then 200 else markFinalized (writeClearing (memory 3) clearing) address
private def committed : CommittedFinalizations := fun binding occurrence observed before stored result =>
  binding = auction ∧ occurrence = 3 ∧ observed = call ∧
  before = memory 3 ∧ stored = after ∧ result = clearing

private theorem secondStep :
    Continuation terms auction base forkTime paid 1 (memory 1) first [] 2 (memory 2) book [] :=
  .submit .refl (laterSnapshot 2 (Or.inl rfl)) ⟨rfl, by decide⟩ secondSubmission

private theorem origin :
    BidOrigin terms auction base forkTime paid 1 2 (memory 2) book [] :=
  .admitted started firstSnapshot ⟨rfl, by decide⟩ firstSubmission secondStep

private theorem refundStep :
    Continuation terms auction base forkTime paid 2 (memory 2) book []
      3 (memory 3) book [(1, 84, 1)] :=
  .refundBid .refl (laterSnapshot 3 (Or.inr rfl)) rfl rfl refundPayment

private theorem setup : Inv54.ClosingRead.FreshSetup (memory 2) :=
  ⟨rfl, by decide, by decide, by decide, by decide⟩

theorem refunded_position :
    quoteAt base (memory 2) 1 = some 100 ∧
    (readBid base (memory 3) 1).settled = true ∧
    position base after 1 = some (9, 0) := by
  obtain ⟨amount, _, _, quote, _, _, _, _, _, positionRead⟩ :=
    committed_position origin refundStep (by decide) rfl setup apart
      (call := call) (eligible := true) (committed := committed)
      (show runObserved base (memory 3) 20 20 true call = some (clearing, after) from rfl)
      ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  have full : amount = 100 := Option.some.inj (quote.symm.trans rfl)
  exact ⟨rfl, rfl, positionRead (full ▸ (by decide : 0 < 100))⟩

theorem cancelled_position :
    position base (markFinalized (writeClearing (memory 3) {})) 1 = some (9, 0) := by
  let cancelled : EngineCall := ⟨0, 0, blockTime 3⟩
  let stored := markFinalized (writeClearing (memory 3) {})
  let committed : CommittedFinalizations := fun binding occurrence observed before after result =>
    binding = auction ∧ occurrence = 3 ∧ observed = cancelled ∧
    before = memory 3 ∧ after = stored ∧ result = {}
  obtain ⟨amount, _, _, quote, _, _, _, _, _, positionRead⟩ :=
    committed_position origin refundStep (by decide) rfl setup apart
      (call := cancelled) (eligible := false) (committed := committed)
      (show runObserved base (memory 3) 20 20 false cancelled = some ({}, stored) from rfl)
      ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  have full : amount = 100 := Option.some.inj (quote.symm.trans rfl)
  exact positionRead (full ▸ (by decide : 0 < 100))

-- A third, cheaper admission rotates the root after bid 1 already quotes a full refund.
private def threeMemory : Memory := fun address =>
  match address.toNat with
  | 6 => 300
  | 8 => 3
  | 18 => 2
  | 112 | 128 => 2^192
  | 113 | 129 => 1
  | 120 => 3 + 2^96 + 2 * 2^192
  | 121 => 3
  | 124 => 12
  | 125 => 1
  | 126 => 21
  | _ => memory 2 address

private def threeTree : Tree := .node 2 42 1 (.node 3 21 1 .empty .empty) firstTree
private def threeBook : Inv51.Auction := ⟨3, encode threeTree⟩

private theorem thirdSubmission :
    Submission base (memory 2) threeMemory book threeBook 12 (deadline - 1) 1 21 300 3
      ⟨3, 300, ⟨12, false, false, 1, 21⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    have key : other.toNat ≠ 3 := fun same => distinct (BitVec.toNat_inj.mp same)
    have address := (cellAddress other 0 (by decide)).1
    have frame : threeMemory (bidCell base other 0) = memory 2 (bidCell base other 0) := by
      simp only [threeMemory]
      split <;> first | rfl | omega
    simp only [readBid, bidField, ownerField, settledField, frame]

theorem later_admission_position :
    quoteAt base (memory 2) 1 = some 100 ∧
    ∃ stored, runObserved base threeMemory 20 20 true call = some (clearing, stored) ∧
      position base stored 1 = some (9, 0) := by
  have snapshot : Snapshot terms base threeMemory threeBook := by
    refine ⟨?_, rfl, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl⟩
    rw [threeBook, (encoded_metadata _).1]
    simp only [threeTree, firstTree, Inv54.BidPrefix.Represents]
    decide
  have step : Continuation terms auction base forkTime paid 2 (memory 2) book []
      3 threeMemory threeBook [] :=
    .submit .refl snapshot ⟨rfl, by decide⟩ thirdSubmission
  let stored : Memory := fun address => if address = 7 then 100 else
    markFinalized (writeClearing threeMemory clearing) address
  have success : runObserved base threeMemory 20 20 true call = some (clearing, stored) := by rfl
  let observed : CommittedFinalizations := fun binding occurrence actual before after result =>
    binding = auction ∧ occurrence = 3 ∧ actual = call ∧ before = threeMemory ∧
    after = stored ∧ result = clearing
  obtain ⟨amount, _, _, quote, _, _, _, _, _, positionRead⟩ :=
    committed_position origin step (by decide) rfl setup apart
      (committed := observed) success ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩
  have full : amount = 100 := Option.some.inj (quote.symm.trans rfl)
  exact ⟨rfl, stored, success, positionRead (full ▸ (by decide : 0 < 100))⟩

theorem winning_control :
    quoteAt base (memory 1) 1 = some 0 ∧
    ∃ preview, Inv54.ClosingRead.preview base (memory 1) true 0 = some preview ∧
      fillAt base (memory 1) 1 preview = some 1 := by
  have origin : BidOrigin terms auction base forkTime paid 1 1 (memory 1) first [] :=
    .admitted started firstSnapshot ⟨rfl, by decide⟩ firstSubmission .refl
  obtain ⟨_, _, amount, preview, lots, _, quoted, read, fill, _, _, _⟩ :=
    catalogue origin secondStep (by decide) rfl ⟨rfl, by decide, by decide, by decide, by decide⟩
  have actual : preview = ⟨84, 1, 100, 84, true⟩ := Option.some.inj (read.symm.trans rfl)
  subst preview
  have filled : lots = 1 := Option.some.inj (fill.symm.trans rfl)
  exact ⟨rfl, _, read, filled ▸ fill⟩

end Inv54.CommittedHistory.Examples

#print axioms Inv54.CommittedHistory.Examples.refunded_position
#print axioms Inv54.CommittedHistory.Examples.winning_control
#print axioms Inv54.CommittedHistory.Examples.cancelled_position

#print axioms Inv54.CommittedHistory.Examples.later_admission_position
