import Inv54BidPrefix
import Inv54Lifecycle

set_option autoImplicit false

namespace Inv54.Composition
open Inv51 Inv51.Storage Lifecycle

/-- Admissions preserve the whole entry, including its limit and lot size. -/
private theorem extensionFacts {s u : Auction} (extension : Extension s u)
    (reachable : Reachable s)
    (positive : ∀ b ∈ s.root.erase.entries, 0 < b.2.1 ∧ 0 < b.2.2) :
    Reachable u ∧ (∀ b ∈ u.root.erase.entries, 0 < b.2.1 ∧ 0 < b.2.2) ∧
      ∀ b ∈ s.root.erase.entries, b ∈ u.root.erase.entries := by
  induction extension with
  | refl => exact ⟨reachable, positive, fun _ mem => mem⟩
  | @submit previous next p n _ pricePos success ih =>
    obtain ⟨previousReachable, previousPositive, retained⟩ := ih
    refine ⟨.submit previousReachable success, ?_⟩
    obtain ⟨_, t, root, _⟩ := reachable_invariant previousReachable
    let added : Entry := (previous.bidCount + 1, p, n)
    change (if previous.bidCount < bidLimit ∧ 0 < n ∧
        (previous.root.insert added).lots ≤ lotLimit then some ⟨added.1, previous.root.insert added⟩
        else none) = some next at success
    split at success
    · rename_i guard
      cases success
      simp only [root, encoded_insert, (encoded_metadata _).1] at previousPositive retained ⊢
      have entries (b : Entry) := (insert_entries added t).mem_iff (a := b)
      refine ⟨?_, fun b mem => (entries b).mpr (List.mem_cons_of_mem _ (retained b mem))⟩
      intro b mem
      rcases List.mem_cons.mp ((entries b).mp mem) with rfl | old
      · exact ⟨pricePos, guard.2.1⟩
      · exact previousPositive b old
    · cases success

/-- Both searches return one common value, determined by the represented snapshot. -/
private theorem readPrefix {base : MappingBase} {memory : Memory} {book : Auction}
    (reachable : Reachable book)
    (represented : BidPrefix.Represents base memory (BidPrefix.rootId memory) book.root.erase)
    (bid : Entry) (member : bid ∈ book.root.erase.entries)
    (target : Id) (key : target.toNat = bid.1) :
    ∃ ahead, BidPrefix.run base memory target 137 (BidPrefix.rootId memory) 0 = some ahead ∧
      bidPrefix bid book.root = some ahead := by
  refine ⟨rank bid book.root.erase.entries,
    BidPrefix.represented_prefix reachable represented bid member target key 137 (by decide), ?_⟩
  obtain ⟨_, t, root, _, sorted, _, unique, _⟩ := reachable_invariant reachable
  rw [root, (encoded_metadata t).1] at member ⊢
  exact model_rank t bid member sorted unique

/-- The opening prefix is shared by the quote and refund. The closing prefix
    reads the same bid key from the represented book retained at finalization. -/
theorem quote_refund_then_position (terms : Terms) (target : Target)
    (base : MappingBase) (opening closing : Memory) (bidId : Id)
    (key : bidId.toNat = target.entry.1) (s : OpenState) (later : Auction)
    (history : Extension genesis s.book) (extension : Extension s.book later)
    (member : target.entry ∈ s.book.root.erase.entries)
    (openingRep : BidPrefix.Represents base opening (BidPrefix.rootId opening) s.book.root.erase)
    (closingRep : BidPrefix.Represents base closing (BidPrefix.rootId closing) later.root.erase)
    (existsBid : target.owner ≠ 0) (unsettled : s.settled = false) (lotPos : 0 < terms.lotValue) :
    ∃ ahead after,
      BidPrefix.run base opening bidId 137 (BidPrefix.rootId opening) 0 = some ahead ∧
      BidPrefix.run base closing bidId 137 (BidPrefix.rootId closing) 0 = some after ∧
      (0 < earlyQuote terms target false s.settled ahead ↔
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0) ∧
      (∀ cap floor : Nat, cap ≤ terms.cap →
        closeFill s.book.root target.entry ahead terms.cap terms.inventory 0 = 0 →
        closeFill later.root target.entry after cap terms.inventory floor = 0) ∧
      ∀ (paid : OpenState) (closed : ClosedState)
        (bidder recipient amount closer now : Nat) (eligible : Bool) (quoteFloor fundedLots : Nat),
        (closeCap terms eligible ≠ 0 →
          fundedLots = funded (closeCap terms eligible) terms.inventory
            (closeFloor eligible quoteFloor) later.root 0) →
        refund terms target s bidder recipient ahead = some (amount, paid) →
        finalize terms (paid.withBook later) closer now eligible quoteFloor fundedLots = some closed →
        amount = target.entry.2.2 * terms.lotValue ∧
        paid.book = s.book ∧ closed.prior.settled = true ∧
        closed.recordedLots =
          closeCount later.root (closeCap terms eligible) terms.inventory (closeFloor eligible quoteFloor) ∧
        bidPosition target closed after = some (bidder, 0) := by
  obtain ⟨reachable, positive, _⟩ :=
    extensionFacts history .genesis (by simp [genesis, Stored.erase, Tree.entries])
  obtain ⟨laterReachable, _, retained⟩ := extensionFacts extension reachable positive
  obtain ⟨ahead, openingRead, prefixNow⟩ :=
    readPrefix reachable openingRep target.entry member bidId key
  obtain ⟨after, closingRead, prefixLater⟩ :=
    readPrefix laterReachable closingRep target.entry (retained _ member) bidId key
  refine ⟨ahead, after, openingRead, closingRead, ?_, ?_, ?_⟩
  · rw [unsettled]
    exact quote_eligibility terms target s.book history member existsBid lotPos ahead prefixNow
  · intro cap floor smaller excluded
    obtain ⟨nowRank, laterRank, nowRead, laterRead, _, persists⟩ :=
      catalogue history extension target.entry member terms.lotValue terms.cap terms.inventory
        cap floor lotPos smaller
    have nowAgreement := Option.some.inj (nowRead.symm.trans prefixNow)
    have laterAgreement := Option.some.inj (laterRead.symm.trans prefixLater)
    rw [nowAgreement, laterAgreement] at persists
    exact persists excluded
  · intro paid closed bidder recipient amount closer now eligible quoteFloor fundedLots
      fundedRead refundSuccess closeSuccess
    have sameBook : paid.book = s.book := by
      simp only [refund] at refundSuccess
      split at refundSuccess <;> cases refundSuccess
      rfl
    exact refund_then_position terms target s paid later closed history member
      (sameBook ▸ extension) lotPos bidder recipient ahead amount closer now eligible quoteFloor
      fundedLots after prefixNow prefixLater fundedRead refundSuccess closeSuccess

end Inv54.Composition

#print axioms Inv54.Composition.quote_refund_then_position
