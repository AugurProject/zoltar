import Inv18CommittedClose

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv18.CommittedClose.Examples

open Inv51.Storage
open Inv18.PublicView (Clearing readScalars previewFinalization)
open Inv54.Finalization (markFinalized writeClearing)
open ClosingRead (Auction Capital FeedConfig Attempt canonical blank quote exposure operands)

private def adapter : Auction := ⟨1, 100, 100, 10500, 21, 100000⟩
private def capital : Capital := ⟨0, 0, 0⟩
private def config : FeedConfig := ⟨480, 1, false⟩
private def deadline := Inv20.deadline 1
private def delayed := Inv20.earliest 1
private def finalDay := deadline - Inv20.day
private def openingDay := finalDay - 1000
private def openingReport : Attempt := ⟨openingDay, 0, openingDay - 480, openingDay, 4, 1, true⟩
private def report : Attempt := ⟨finalDay, 0, finalDay - 480, finalDay, 2, 1, true⟩
private def reports := [openingReport, report]
private noncomputable def selected := quote config (canonical deadline config reports blank)

private theorem opening_report :
    quote config (ClosingRead.canonicalStep deadline config blank openingReport) =
      (openingReport.event config).2.2.quote := by
  rw [ClosingRead.canonical_step]
  change Inv20.update deadline openingDay 0 true false (quote config blank)
    (openingReport.event config).2.2 = _
  unfold Inv20.update
  rw [if_pos (by unfold Inv20.reportingOpen Inv20.Completion.accepted; decide)]

private theorem selected_report : selected = (report.event config).2.2.quote := by
  change quote config (ClosingRead.canonicalStep deadline config
    (ClosingRead.canonicalStep deadline config blank openingReport) report) = _
  rw [ClosingRead.canonical_step]
  change Inv20.update deadline finalDay 0 true false
    (quote config (ClosingRead.canonicalStep deadline config blank openingReport))
    (report.event config).2.2 = _
  rw [opening_report]
  unfold Inv20.update
  rw [if_pos (by unfold Inv20.reportingOpen Inv20.Completion.accepted; decide)]

private def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

open Inv51 Inv54 Inv54.Lifecycle Inv18.PublicHistory
open Inv18.Eligible (MatchesTerms)
open Inv54.Finalization (MappingApart changedCells)

private def terms : Inv54.Lifecycle.Terms := ⟨deadline, 100, 1, 100, 21, 20⟩
private def auction : AuctionBinding := ⟨20, 21, 22, 23, 42⟩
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

private theorem trace :
    Trace terms auction base forkTime paid 3 (memory 3) book [(1, 84, 1)] := by
  have started : Trace terms auction base forkTime paid 0 (memory 0) genesis [] :=
    .start ⟨⟨rfl, rfl⟩, rfl, matching 0, rfl, rfl⟩
  have firstSnapshot : Snapshot terms base (memory 1) first :=
    ⟨by
      rw [first, (encoded_metadata _).1]
      simp only [firstTree, Inv54.BidPrefix.Represents]
      decide, rfl, matching 1, rfl, rfl⟩
  have finalTreeRep (phase : Nat) (atBook : phase = 2 ∨ phase = 3) :
      Inv54.BidPrefix.Represents base (memory phase) (Inv54.BidPrefix.rootId (memory phase))
        book.root.erase := by
    rw [book, (encoded_metadata _).1]
    simp only [finalTree, Inv54.BidPrefix.Represents]
    rcases atBook with rfl | rfl <;> decide
  have one := started.submit firstSnapshot ⟨rfl, by decide⟩ firstSubmission
  have two := one.submit
    ⟨finalTreeRep 2 (Or.inl rfl), rfl, matching 2, rfl, rfl⟩ ⟨rfl, by decide⟩ secondSubmission
  exact two.refundBid
    ⟨finalTreeRep 3 (Or.inr rfl), rfl, matching 3, rfl, rfl⟩ rfl rfl refundPayment

private theorem selected_eligible (fork : Nat) (valid : fork = 0 ∨ deadline < fork) :
    Inv20.eligible deadline fork (exposure adapter capital) adapter.inventory selected := by
  rw [selected_report]
  apply (Inv20.eligible_iff _ _ _ _ _).mpr
  exact ⟨valid, by decide, by decide, by decide, by decide, by decide⟩

private theorem args (fork : Nat) (valid : fork = 0 ∨ deadline < fork) :
    operands 1 fork adapter capital selected = (1, 63) := by
  rw [ClosingRead.eligible_operands _ _ _ _ _ (selected_eligible fork valid), selected_report]
  decide

private def call : EngineCall := ⟨1, 63, blockTime 3⟩
private def clearing : Clearing := ⟨63, 1, 100, 63, true⟩
private def after : Memory := fun address =>
  if address = 7 then 200 else markFinalized (writeClearing (memory 3) clearing) address
private def committed : CommittedFinalizations := fun binding occurrence observed before stored result =>
  binding = auction ∧ occurrence = 3 ∧ observed = call ∧
  before = memory 3 ∧ stored = after ∧ result = clearing

/-- Two public submissions precede the deadline. The displaced bid is refunded
    after the deadline, and the engine is finalized later still. -/
private def survivingFeasible :=
  FixedPrefix.PrefixFeasible (demand [(2, 42, 1)]) 1 100 63
    (Inv18.OrdinalPrices.selectedMinimum [(2, 42, 1)])

theorem stored_positive :
    blockTime 2 > deadline ∧ call.timestamp > blockTime 2 ∧
    openingDay + Inv20.day ≤ deadline ∧
    Inv20.funded openingDay (exposure adapter capital) adapter.inventory true
      (openingReport.event config).2.2.quote ∧
    ClosingRead.floorFor adapter (openingReport.event config).2.2.quote.price =
      auction.minimumCollateralAttoRepPerLot.toNat ∧
    readScalars (memory 0) = ⟨false, {}, BitVec.ofNat 256 deadline, 1, 21, 100, 100⟩ ∧
    scalar (memory 0) maximumField = adapter.inventory - adapter.inventory % adapter.grid ∧
    scalar (memory 0) depositedField = 0 ∧ scalar (memory 0) withdrawnField = 0 ∧
    (readBid base (memory 3) 1).settled = true ∧
    (call.cap.toNat, call.floor.toNat) = (1, 63) ∧
    (∃ records : List RefundPayout,
      records.map (fun record => record.id.toNat) = [1] ∧
      ∀ record ∈ records, paid auction record ∧ record.occurrence < 3) ∧
    book.root.erase.entries.filter (fun bid => !([1] : List Nat).contains bid.1) = [(2, 42, 1)] ∧
    (readScalars after).finalized = true ∧ (readScalars after).clearing = ⟨63, 1, 100, 63, true⟩ ∧
    (∀ cap floor fuel, previewFinalization base after cap floor fuel = some clearing) ∧
    survivingFeasible (readScalars after).clearing.filledLots ∧
    (∀ j, survivingFeasible j → j ≤ (readScalars after).clearing.filledLots) := by
  have opened : OpenedTerms terms auction 1 adapter :=
    ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, by decide⟩
  have live := args delayed (Or.inr (by decide))
  have floorFits : (operands 1 delayed adapter capital selected).2 < 2^256 := by
    rw [live]
    decide
  have flag : eligibleFlag 1 delayed adapter capital selected = true := by
    classical
    exact decide_eq_true (selected_eligible delayed (Or.inr (by decide)))
  have reads : (call.cap.toNat, call.floor.toNat) = operands 1 delayed adapter capital selected :=
    live.symm
  have success : runObserved base (memory 3) 20 20
      (eligibleFlag 1 delayed adapter capital selected) call = some (clearing, after) := by
    rw [flag]
    rfl
  obtain ⟨_, _, pair, refunds, finalized, stored, preview, feasible, greatest, _⟩ :=
    accounting (blockTime := blockTime) (pre := reports) (post := [])
      trace opened apart (by decide) (.empty capital) (.empty capital)
      (.forked delayed (by decide)) rfl (by simp) floorFits rfl reads success
      (show committed auction 3 call (memory 3) after clearing from
        ⟨rfl, rfl, rfl, rfl, rfl, rfl⟩)
  change (call.cap.toNat, call.floor.toNat) = operands 1 0 adapter capital selected at pair
  rw [args 0 (Or.inl rfl)] at pair
  change FixedPrefix.PrefixFeasible _ (operands 1 0 adapter capital selected).1 _
    (operands 1 0 adapter capital selected).2 _ clearing.filledLots at feasible
  change ∀ j, FixedPrefix.PrefixFeasible _ (operands 1 0 adapter capital selected).1 _
    (operands 1 0 adapter capital selected).2 _ j → j ≤ clearing.filledLots at greatest
  rw [args 0 (Or.inl rfl)] at feasible greatest
  obtain ⟨records, ids, payouts, _⟩ := refunds
  exact ⟨by decide, by decide, by decide, by unfold Inv20.funded; decide, rfl, rfl, rfl, rfl, rfl, rfl,
    pair, ⟨records, ids, payouts⟩,
    rfl, finalized, stored, preview, stored.symm ▸ feasible, stored.symm ▸ greatest⟩

/-- A zero clearing cannot establish the calldata readback. Both engine runs
    succeed and write the very same memory on the initialized empty book. -/
theorem empty_book_rejects_output_only :
    let wrong : EngineCall := ⟨0, 0, call.timestamp⟩
    let stored := markFinalized (writeClearing (memory 0) {})
    runObserved base (memory 0) 20 20 true call = some ({}, stored) ∧
    runObserved base (memory 0) 20 20 false wrong = some ({}, stored) ∧
    (call.cap.toNat, call.floor.toNat) = operands 1 delayed adapter capital selected ∧
    (wrong.cap.toNat, wrong.floor.toNat) ≠ operands 1 delayed adapter capital selected := by
  have live := args delayed (Or.inr (by decide))
  dsimp only
  rw [live]
  exact ⟨rfl, rfl, rfl, by decide⟩

end Inv18.CommittedClose.Examples

#print axioms Inv18.CommittedClose.Examples.stored_positive
#print axioms Inv18.CommittedClose.Examples.empty_book_rejects_output_only
