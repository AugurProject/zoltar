import Eligibility
import Inv54CommittedHistory

set_option autoImplicit false

namespace Inv54.Eligibility

open Inv51 Inv51.Storage
open Inv18.PublicView (Clearing readScalars)
open Inv18.PublicHistory (readBid)
open Inv54.BidPrefix (Represents rootId add256)
open Inv54.CommittedHistory (quoteAt fillAt)
open Inv54.ClosingRead (FreshSetup termsAt)

structure Snapshot (terms : Terms) (s : OpenBook) (base : MappingBase) (memory : Memory) : Prop where
  tree : Represents base memory (rootId memory) s.book.root.erase
  setup : FreshSetup memory
  lotValue : (readScalars memory).lotAttoEth.toNat = terms.lotValue
  cap : (readScalars memory).targetLots.toNat = terms.originalCap
  inventory : (readScalars memory).inventoryAttoRep.toNat = terms.inventory

structure RowReads (s : OpenBook) (base : MappingBase) (memory : Memory) (id : Id) (bid : Bid) : Prop where
  owner : (readBid base memory id).owner.toNat = bid.owner
  minimum : (readBid base memory id).minimum = bid.minimum
  lots : (readBid base memory id).lots = bid.lots
  settled : (readBid base memory id).settled = s.settled id.toNat

private theorem packed_prefix {terms : Terms} {s : OpenBook} {base : MappingBase} {memory : Memory}
    {id : Id} {bid : Bid} (run : History terms empty s) (snap : Snapshot terms s base memory)
    (read : s.bids id.toNat = some bid) :
    Inv54.BidPrefix.run base memory id 137 (rootId memory) 0 =
      some (rank (bid.entry id.toNat) s.entries) :=
  Inv54.BidPrefix.represented_prefix
    (Inv18.Book.StorageRows.admission_facts run.extension).1 snap.tree _
    ((run.reached.rows _ _ _).mpr ⟨bid, read, rfl, rfl⟩) id rfl 137 (by decide)

theorem quote_readback {terms : Terms} {s : OpenBook} {base : MappingBase} {memory : Memory}
    {id : Id} {bid : Bid} (run : History terms empty s) (snap : Snapshot terms s base memory)
    (read : s.bids id.toNat = some bid) (row : RowReads s base memory id bid)
    (owner : bid.owner ≠ 0) (unsettled : s.settled id.toNat = false) :
    quoteAt base memory id = quote terms s id.toNat := by
  have nonzero : (readBid base memory id).owner ≠ 0#160 := by
    intro missing
    exact owner (row.owner.symm.trans (congrArg BitVec.toNat missing))
  have ⟨price, _, escrow⟩ := run.reached.admitted _ _ read
  have fits := Nat.lt_of_le_of_lt escrow (by decide : lotLimit < 2^256)
  have logical := (allocation_threshold run.reached read terms.originalCap 0).1
  simp only [quoteAt, quote, read, row.minimum, row.lots, row.settled, unsettled,
    snap.setup.fresh, snap.cap, snap.lotValue, snap.inventory, packed_prefix run snap read, logical]
  simp [owner, nonzero, Nat.ne_of_gt price, openRefund, capacity, Bid.entry, add256, fits]
  split <;> rfl

theorem controller_count {terms : Terms} {s : OpenBook} {base : MappingBase} {memory : Memory}
    (run : History terms empty s) (snap : Snapshot terms s base memory)
    (authority : Nat) (eligible : Bool) (floor : Word)
    (aligned : Lifecycle.closeFloor eligible floor.toNat % (termsAt memory authority).grid = 0) :
    let op := controllerOperands terms eligible floor.toNat
    ∃ result, Inv54.ClosingRead.preview base memory eligible floor = some result ∧
      result.filledLots = closeCount s.book.root op.1 terms.inventory op.2 := by
  obtain ⟨result, preview, count⟩ :=
    Inv54.ClosingRead.represented_close_read run.extension snap.tree snap.setup authority eligible floor aligned
  refine ⟨result, preview, ?_⟩
  have funded := Inv54.ClosingRead.funded_read run.extension snap.tree
  cases eligible
  · simp [Lifecycle.closeCap] at count
    simpa [controllerOperands, closeCount] using count.symm
  · by_cases zero : terms.originalCap = 0
    · simp [termsAt, Lifecycle.closeCap, snap.cap, zero] at count
      simpa [controllerOperands, closeCount, zero] using count.symm
    · simp [termsAt, Lifecycle.closeCap, Lifecycle.closeFloor, snap.cap, snap.inventory,
        zero, funded] at count
      simpa [controllerOperands, closeCount, zero] using count.symm

theorem fill_readback {terms : Terms} {s : OpenBook} {base : MappingBase} {memory : Memory}
    {id : Id} {bid : Bid} {result : Clearing} (run : History terms empty s)
    (snap : Snapshot terms s base memory) (read : s.bids id.toNat = some bid)
    (row : RowReads s base memory id bid) {cap floor : Nat}
    (count : result.filledLots = closeCount s.book.root cap terms.inventory floor) :
    fillAt base memory id result = some (allocation terms s (bid.entry id.toNat) cap floor) := by
  simp [fillAt, packed_prefix run snap read, count, show bidWeight base memory id = bid.lots from row.lots,
    allocation, closeFill, Bid.entry]

/-- The selected bid is read on the same book as the committed clearing,
even if the open refund has subsequently set its settlement flag. -/
theorem committed_position {terms : Terms} {s : OpenBook} {base : MappingBase}
    {memory stored : Memory} {id : Id} {bid : Bid} {result : Clearing}
    {sender authority now : Nat} {eligible : Bool} {floor : Word}
    (run : History terms empty s) (snap : Snapshot terms s base memory)
    (read : s.bids id.toNat = some bid) (row : RowReads s base memory id bid)
    (owner : bid.owner ≠ 0) (apart : Finalization.MappingApart base)
    (aligned : Lifecycle.closeFloor eligible floor.toNat % (termsAt memory authority).grid = 0)
    (success : Finalization.run base memory sender authority now eligible floor = some (result, stored)) :
    let op := controllerOperands terms eligible floor.toNat
    Finalization.position base stored id =
      some (bid.owner, allocation terms s (bid.entry id.toNat) op.1 op.2) := by
  obtain ⟨preview, finalized, clearing, _, words, prefixFrame⟩ :=
    Finalization.successful_readback apart success
  obtain ⟨expected, expectedPreview, count⟩ := controller_count run snap authority eligible floor aligned
  have same := Option.some.inj (expectedPreview.symm.trans preview)
  subst expected
  have ownerStored : Finalization.bidOwner base stored id = bid.owner := by
    simpa [Finalization.bidOwner, Finalization.bidderField, readBid,
      Inv18.PublicHistory.bidField, Inv18.PublicHistory.ownerField, words id 0 (by decide)] using row.owner
  have lotsStored : bidWeight base stored id = bid.lots := by
    unfold bidWeight
    rw [words id bidLots.slot (by decide)]
    exact row.lots
  simp [Finalization.position, finalized, clearing, ownerStored, owner, lotsStored,
    prefixFrame id 137, packed_prefix run snap read, count, allocation, closeFill, Bid.entry]

theorem public_catalogue {terms : Terms} {s : OpenBook} {base : MappingBase}
    {memory : Memory} {id : Id} {bid : Bid}
    (run : History terms empty s) (snap : Snapshot terms s base memory)
    (read : s.bids id.toNat = some bid) (row : RowReads s base memory id bid)
    (owner : bid.owner ≠ 0) (unsettled : s.settled id.toNat = false) :
    ∃ amount result lots, quoteAt base memory id = some amount ∧
      Inv54.ClosingRead.preview base memory true 0 = some result ∧
      fillAt base memory id result = some lots ∧ (0 < amount ↔ lots = 0) ∧
      ∀ t, History terms s t → ∀ cap floor, cap ≤ terms.originalCap → 0 < amount →
        allocation terms t (bid.entry id.toNat) cap floor = 0 := by
  obtain ⟨amount, quoted, _, exactEligibility, _, _⟩ :=
    catalogue run .refl read owner unsettled
  obtain ⟨result, preview, count⟩ := controller_count run snap 0 true 0 (by
    simp [Lifecycle.closeFloor])
  refine ⟨amount, result, _, (quote_readback run snap read row owner unsettled).trans quoted,
    preview, fill_readback run snap read row count, exactEligibility, ?_⟩
  intro t later cap floor smaller positive
  obtain ⟨_, otherQuote, _, exactLater, persists, _⟩ := catalogue run later read owner unsettled
  have amounts := Option.some.inj (quoted.symm.trans otherQuote)
  exact persists (exactLater.mp (amounts ▸ positive)) cap floor smaller

theorem public_committed_exclusion {terms : Terms} {s t : OpenBook} {base : MappingBase}
    {atQuote beforeClose stored : Memory} {id : Id} {bid : Bid} {result : Clearing}
    {sender authority now amount : Nat} {eligible : Bool} {floor : Word}
    (run : History terms empty s) (later : History terms s t)
    (opening : Snapshot terms s base atQuote) (closing : Snapshot terms t base beforeClose)
    (read : s.bids id.toNat = some bid)
    (openingRow : RowReads s base atQuote id bid) (closingRow : RowReads t base beforeClose id bid)
    (owner : bid.owner ≠ 0) (unsettled : s.settled id.toNat = false)
    (quoted : quoteAt base atQuote id = some amount) (positive : 0 < amount)
    (apart : Finalization.MappingApart base)
    (aligned : Lifecycle.closeFloor eligible floor.toNat % (termsAt beforeClose authority).grid = 0)
    (success : Finalization.run base beforeClose sender authority now eligible floor = some (result, stored)) :
    Finalization.position base stored id = some (bid.owner, 0) := by
  obtain ⟨observed, _, _, quoteResult, _, _, _, excluded⟩ :=
    public_catalogue run opening read openingRow owner unsettled
  have observedPositive : 0 < observed := Option.some.inj (quoted.symm.trans quoteResult) ▸ positive
  have laterRead := ((later.facts run.reached).2 _ _ read).1
  have position := committed_position (run.append later) closing laterRead closingRow owner apart aligned success
  cases eligible
  · simpa [controllerOperands, excluded t later 0 0 (Nat.zero_le _) observedPositive] using position
  · simpa [controllerOperands, excluded t later terms.originalCap floor.toNat (Nat.le_refl _)
      observedPositive] using position

end Inv54.Eligibility

#print axioms Inv54.Eligibility.quote_readback
#print axioms Inv54.Eligibility.controller_count
#print axioms Inv54.Eligibility.fill_readback
#print axioms Inv54.Eligibility.committed_position
#print axioms Inv54.Eligibility.public_catalogue
#print axioms Inv54.Eligibility.public_committed_exclusion
