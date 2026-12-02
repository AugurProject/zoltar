import PublicHistory

set_option autoImplicit false
set_option maxRecDepth 4096

namespace Inv18.PublicHistory.Examples

open Inv51 Inv51.Storage Inv54 Inv54.Lifecycle
open Inv18.PublicView (previewFinalization)

private def terms : Terms := ⟨10, 3, 6, 12, 2, 1⟩
private def firstTree : Tree := .node 1 6 3 .empty .empty
private def secondTree : Tree := .node 1 6 3 (.node 2 4 3 .empty .empty) .empty
private def finalTree : Tree := .node 2 4 3 (.node 3 2 3 .empty .empty) firstTree
private def first : Auction := ⟨1, encode firstTree⟩
private def second : Auction := ⟨2, encode secondTree⟩
private def finalBook : Auction := ⟨3, encode finalTree⟩

private def base : MappingBase := fun key slot =>
  BitVec.ofNat 256 (100 + 8 * key.toNat + if slot.toNat = nodesSlot then 4 else 0)

private def memory (phase : Nat) : Memory := fun address =>
  BitVec.ofNat 256 (match address.toNat with
    | 0 => 10
    | 1 => 3
    | 2 => 6
    | 3 | 4 => 12
    | 5 => 2
    | 6 => if phase = 0 then 0 else if phase = 1 then 9 else if phase < 4 then 18 else 27
    | 7 => if phase ≥ 5 then 18 else if phase ≥ 3 then 9 else 0
    | 8 => if phase < 2 then phase else if phase < 4 then 2 else 3
    | 18 => if phase = 0 then 0 else if phase < 4 then 1 else 2
    | 108 => if phase = 0 then 0 else 9 + if phase ≥ 3 then 2^160 else 0
    | 109 => if phase ≥ 1 then 3 else 0
    | 110 => if phase ≥ 1 then 6 else 0
    | 112 => if phase = 2 ∨ phase = 3 then 2 else 0
    | 113 => if phase = 2 ∨ phase = 3 then 6 else if phase ≥ 1 then 3 else 0
    | 116 => if phase ≥ 2 then 11 + (if phase ≥ 5 then 2^160 else 0) else 0
    | 117 => if phase ≥ 2 then 3 else 0
    | 118 => if phase ≥ 2 then 4 else 0
    | 120 => if phase ≥ 4 then 3 + 2^96 else 0
    | 121 => if phase ≥ 4 then 9 else if phase ≥ 2 then 3 else 0
    | 124 => if phase ≥ 4 then 13 else 0
    | 125 => if phase ≥ 4 then 3 else 0
    | 126 => if phase ≥ 4 then 2 else 0
    | 129 => if phase ≥ 4 then 3 else 0
    | _ => 0)

private theorem openingTerms (phase : Nat) : Inv18.Eligible.MatchesTerms terms (memory phase) :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

private def auction : AuctionBinding := ⟨20, 21, 22, 23, 2⟩

private def forkTime : ForkTimeReads := fun occurrence zoltar universeId =>
  if occurrence < 4 ∧ zoltar = auction.zoltar ∧ universeId = auction.universeId then 0 else 1

private def firstPayout : RefundPayout := ⟨2, 1, 10, 9⟩
private def secondPayout : RefundPayout := ⟨4, 2, 10, 9⟩

private def paid : CommittedRefunds := fun binding record =>
  binding = auction ∧ (record = firstPayout ∨ record = secondPayout)

private theorem bidAddress (id : Id) :
    (bidCell base id 0).toNat = 100 + 8 * id.toNat := by
  have bound := id.isLt
  have extendFits : id.toNat < 2^256 := by omega
  have fits : 100 + 8 * id.toNat < 2^256 := by omega
  simp [bidCell, base, bidsSlot, nodesSlot, Nat.mod_eq_of_lt extendFits, Nat.mod_eq_of_lt fits]

private theorem submissionFrames (phase : Nat) (id : Id)
    (admission : (phase = 0 ∧ id = 1) ∨ (phase = 1 ∧ id = 2) ∨ (phase = 3 ∧ id = 3)) :
    ∀ other, other ≠ id → memory (phase + 1) (bidCell base other 0) = memory phase (bidCell base other 0) := by
  intro other distinct
  have key : other.toNat ≠ id.toNat := fun same => distinct (BitVec.toNat_inj.mp same)
  have address := bidAddress other
  rcases admission with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ <;>
    (first | change other.toNat ≠ 1 at key | change other.toNat ≠ 2 at key | change other.toNat ≠ 3 at key) <;>
    simp only [memory] <;> split <;> first | rfl | omega

private theorem firstSubmission :
    Submission base (memory 0) (memory 1) genesis first 9 1 3 6 9 1
      ⟨1, 9, ⟨9, false, false, 3, 6⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrames 0 1 (Or.inl ⟨rfl, rfl⟩) other distinct]

private theorem secondSubmission :
    Submission base (memory 1) (memory 2) first second 11 2 3 4 18 2
      ⟨2, 18, ⟨11, false, false, 3, 4⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrames 1 2 (Or.inr (Or.inl ⟨rfl, rfl⟩)) other distinct]

private theorem refundPayment :
    Payment auction base paid 2 (memory 2) (memory 3) 1 9 10 ⟨9, 9⟩ := by
  refine ⟨rfl, rfl, rfl, ⟨rfl, Or.inl rfl⟩, rfl, ?_, ?_⟩
  · intro other
    have address := bidAddress other
    simp only [readBid, bidField, ownerField, memory]
    split <;> first | rfl | omega
  · intro other distinct
    have key : other.toNat ≠ 1 := fun same => distinct (BitVec.toNat_inj.mp same)
    have address := bidAddress other
    simp only [readBid, bidField, settledField, memory]
    split <;> first | rfl | omega

private theorem finalSubmission :
    Submission base (memory 3) (memory 4) second finalBook 13 3 3 2 18 3
      ⟨3, 27, ⟨13, false, false, 3, 2⟩⟩ := by
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, by decide, rfl, ?_, ?_⟩
  all_goals
    intro other distinct
    simp only [readBid, bidField, ownerField, settledField,
      submissionFrames 3 3 (Or.inr (Or.inr ⟨rfl, rfl⟩)) other distinct]

private theorem fixture :
    Trace terms auction base forkTime paid 4 (memory 4) finalBook [(1, 6, 3)] := by
  have started : Trace terms auction base forkTime paid 0 (memory 0) genesis [] :=
    .start ⟨⟨rfl, rfl⟩, rfl, openingTerms 0, rfl, rfl⟩
  have firstSnapshot : Snapshot terms base (memory 1) first :=
    ⟨by
      rw [first, (encoded_metadata _).1]
      simp only [firstTree, Inv54.BidPrefix.Represents]
      decide, rfl, openingTerms 1, rfl, rfl⟩
  have secondTreeRep (phase : Nat) (atSecond : phase = 2 ∨ phase = 3) :
      Inv54.BidPrefix.Represents base (memory phase) (Inv54.BidPrefix.rootId (memory phase))
        second.root.erase := by
    rw [second, (encoded_metadata _).1]
    simp only [secondTree, Inv54.BidPrefix.Represents]
    rcases atSecond with rfl | rfl <;> decide
  have one := started.submit firstSnapshot ⟨rfl, by decide⟩ firstSubmission
  have two := one.submit
    ⟨secondTreeRep 2 (Or.inl rfl), rfl, openingTerms 2, rfl, rfl⟩ ⟨rfl, by decide⟩ secondSubmission
  have refunded := two.refundBid
    ⟨secondTreeRep 3 (Or.inr rfl), rfl, openingTerms 3, rfl, rfl⟩ rfl rfl refundPayment
  exact refunded.submit ⟨by
    rw [finalBook, (encoded_metadata _).1]
    simp only [finalTree, firstTree, Inv54.BidPrefix.Represents]
    decide, rfl, openingTerms 4, rfl, rfl⟩ ⟨rfl, by decide⟩ finalSubmission

/-- An equal-price candidate counts the earlier equal-price lot and still passes. -/
theorem equal_price_admitted :
    let oneLot : Memory := fun address =>
      if address = 6 then 3 else if address = 109 ∨ address = 113 then 1 else memory 1 address
    pricePrefix base oneLot 6 138 (Inv54.BidPrefix.rootId oneLot) 0 = some 1 ∧
    submitWrites base oneLot 11 2 1 6 6 = some ⟨2, 6, ⟨11, false, false, 1, 6⟩⟩ :=
  ⟨rfl, rfl⟩

/-- A later, cheaper bid displaces bid 1. Its paid refund survives a third
    submission and rotation. The low-floor preview fills bid 3. -/
theorem paid_then_admit_and_preview :
    let eligible := [(3, 2, 3), (2, 4, 3)]
    let feasible := fun p => FixedPrefix.PrefixFeasible 6 6 12 p
      (Inv18.OrdinalPrices.selectedMinimum eligible)
    finalBook.root.erase.entries.filter (fun bid => !([1] : List Nat).contains bid.1) = eligible ∧
      (readBid base (memory 4) 1).settled = true ∧
      previewFinalization base (memory 4) 6 4 138 = some ⟨4, 3, 9, 12, false⟩ ∧
      previewFinalization base (memory 4) 6 6 138 = some ⟨6, 2, 6, 12, false⟩ ∧
      feasible 4 3 ∧ (∀ j, feasible 4 j → j ≤ 3) ∧
      feasible 6 2 ∧ (∀ j, feasible 6 j → j ≤ 2) ∧ 2 ≤ 3 := by
  obtain ⟨low, high, lowRead, highRead, lowFits, lowMax, highFits, highMax, ordered⟩ :=
    fixture.preview_floor_order (by decide) 6 4 6 138 (by decide) (by decide)
      (by decide) rfl rfl (by decide) (by decide) (by decide)
  change some ⟨4, 3, 9, 12, false⟩ = some low at lowRead
  change some ⟨6, 2, 6, 12, false⟩ = some high at highRead
  cases lowRead
  cases highRead
  exact ⟨rfl, fixture.history.2.2.1 1 (by decide), rfl, rfl,
    lowFits, lowMax, highFits, highMax, ordered⟩

private def overwrite (before : Memory) (slot value : Word) : Memory :=
  fun address => if address = slot then value else before address

theorem submission_frames_reject_mismatch :
    ¬ Submission base (memory 1) (overwrite (memory 2) 108 12)
      first second 11 2 3 4 18 2 ⟨2, 18, ⟨11, false, false, 3, 4⟩⟩ ∧
    ¬ Submission base (memory 1) (overwrite (memory 2) 7 1)
      first second 11 2 3 4 18 2 ⟨2, 18, ⟨11, false, false, 3, 4⟩⟩ := by
  constructor
  · intro step
    have owner := step.ownerFrame 1 (by decide)
    contradiction
  · intro step
    have withdrawn := step.withdrawalFrame
    contradiction

theorem refund_frames_reject_mismatch :
    ¬ Payment auction base paid 2 (memory 2) (overwrite (memory 3) 108 (2^160 + 12))
      1 9 10 ⟨9, 9⟩ ∧
    ¬ Payment auction base paid 2 (memory 2) (overwrite (memory 3) 6 19)
      1 9 10 ⟨9, 9⟩ := by
  constructor
  · intro step
    have owner := step.ownerFrame 1
    contradiction
  · intro step
    have deposited := step.depositFrame
    contradiction

theorem controller_gates_reject_mismatch :
    submitWrites base (memory 3) 13 3 3 2 18 = some ⟨3, 27, ⟨13, false, false, 3, 2⟩⟩ ∧
      ¬ ControllerAdmission auction forkTime 4 2 ∧
      ¬ ControllerAdmission { auction with universeId := 24 } forkTime 3 2 ∧
      ¬ ControllerAdmission { auction with minimumCollateralAttoRepPerLot := 4 } forkTime 3 2 := by
  refine ⟨finalSubmission.success, ?_, ?_, ?_⟩
  · intro guards
    have fork := guards.unforked
    exact (by decide : (1 : Word) ≠ 0) fork
  · intro guards
    have fork := guards.unforked
    exact (by decide : (1 : Word) ≠ 0) fork
  · intro guards
    have floor := guards.backsLots
    contradiction

private def firstOnly : CommittedRefunds := fun binding record =>
  binding = auction ∧ record = firstPayout

theorem payout_rejects_mismatched_occurrence_and_bid :
    ¬ Payment auction base firstOnly 4 (memory 4) (memory 5) 2 11 10 ⟨9, 18⟩ ∧
    ¬ firstOnly auction { firstPayout with occurrence := 4 } ∧
    ¬ firstOnly auction { firstPayout with id := 2 } := by
  refine ⟨?_, ?_, ?_⟩
  · intro step
    have occurrence := congrArg RefundPayout.occurrence step.payout.2
    contradiction
  · intro wrong
    have occurrence := congrArg RefundPayout.occurrence wrong.2
    contradiction
  · intro wrong
    have key := congrArg RefundPayout.id wrong.2
    contradiction

private theorem secondRefundPayment :
    Payment auction base paid 4 (memory 4) (memory 5) 2 11 10 ⟨9, 18⟩ := by
  refine ⟨rfl, rfl, rfl, ⟨rfl, Or.inr rfl⟩, rfl, ?_, ?_⟩
  · intro other
    have address := bidAddress other
    simp only [readBid, bidField, ownerField, memory]
    split <;> first | rfl | omega
  · intro other distinct
    have key : other.toNat ≠ 2 := fun same => distinct (BitVec.toNat_inj.mp same)
    have address := bidAddress other
    simp only [readBid, bidField, settledField, memory]
    split <;> first | rfl | omega

theorem equal_payouts_have_separate_log_records :
    Trace terms auction base forkTime paid 5 (memory 5) finalBook [(2, 4, 3), (1, 6, 3)] ∧
    ∃ records : List RefundPayout, records = [secondPayout, firstPayout] ∧
      (∀ record ∈ records, paid auction record) ∧
      secondPayout.recipient = firstPayout.recipient ∧ secondPayout.amount = firstPayout.amount := by
  have snapshot : Snapshot terms base (memory 5) finalBook :=
    ⟨by
      rw [finalBook, (encoded_metadata _).1]
      simp only [finalTree, firstTree, Inv54.BidPrefix.Represents]
      decide, rfl, openingTerms 5, rfl, rfl⟩
  have trace := fixture.refundBid snapshot rfl rfl secondRefundPayment
  refine ⟨trace, ?_⟩
  obtain ⟨records, ids, committed, _⟩ := trace.refund_log_complete
  refine ⟨records, ?_, fun record member => (committed record member).1, rfl, rfl⟩
  change records.map (fun record => record.id.toNat) = [2, 1] at ids
  cases records with
  | nil => simp at ids
  | cons newer tail =>
    cases tail with
    | nil => simp at ids
    | cons older tail =>
      simp only [List.map_cons, List.cons.injEq] at ids
      have newerPaid := (committed newer (by simp)).1.2
      have olderPaid := (committed older (by simp)).1.2
      have newerEq : newer = secondPayout := by
        rcases newerPaid with rfl | same
        · exact False.elim ((by decide : (1 : Nat) ≠ 2) ids.1)
        · exact same
      have olderEq : older = firstPayout := by
        rcases olderPaid with same | rfl
        · exact same
        · exact False.elim ((by decide : (2 : Nat) ≠ 1) ids.2.1)
      rw [newerEq, olderEq, List.map_eq_nil_iff.mp ids.2.2]

end Inv18.PublicHistory.Examples

#print axioms Inv18.PublicHistory.Examples.equal_price_admitted
#print axioms Inv18.PublicHistory.Examples.paid_then_admit_and_preview
#print axioms Inv18.PublicHistory.Examples.submission_frames_reject_mismatch
#print axioms Inv18.PublicHistory.Examples.refund_frames_reject_mismatch
#print axioms Inv18.PublicHistory.Examples.controller_gates_reject_mismatch
#print axioms Inv18.PublicHistory.Examples.payout_rejects_mismatched_occurrence_and_bid
#print axioms Inv18.PublicHistory.Examples.equal_payouts_have_separate_log_records
