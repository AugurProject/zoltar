import Inv18CommittedClose
import TwoBidAuction

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv18.CommittedClose.Examples

open TwoBidAuction

open Inv51.Storage
open Inv18.PublicView (Clearing readScalars previewFinalization)
open Inv54.Finalization (markFinalized writeClearing)
open ClosingRead (Auction Capital FeedConfig Attempt canonical blank quote exposure operands)

private def adapter : Auction := ⟨1, 100, 100, 10500, 21, 100000⟩
private def capital : Capital := ⟨0, 0, 0⟩
private def config : FeedConfig := ⟨480, 1, false⟩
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
  rw [ite_eq_left (by unfold Inv20.reportingOpen Inv20.Completion.accepted; decide)]

private theorem selected_report : selected = (report.event config).2.2.quote := by
  change quote config (ClosingRead.canonicalStep deadline config
    (ClosingRead.canonicalStep deadline config blank openingReport) report) = _
  rw [ClosingRead.canonical_step]
  change Inv20.update deadline finalDay 0 true false
    (quote config (ClosingRead.canonicalStep deadline config blank openingReport))
    (report.event config).2.2 = _
  rw [opening_report]
  unfold Inv20.update
  rw [ite_eq_left (by unfold Inv20.reportingOpen Inv20.Completion.accepted; decide)]

open Inv51 Inv54 Inv54.Lifecycle Inv18.PublicHistory

private def auction : AuctionBinding := ⟨20, 21, 22, 23, 42⟩
private abbrev paid := paidFor auction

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
    ⟨finalTreeRep 3 (Or.inr rfl), rfl, matching 3, rfl, rfl⟩ rfl rfl (refundPayment auction)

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
