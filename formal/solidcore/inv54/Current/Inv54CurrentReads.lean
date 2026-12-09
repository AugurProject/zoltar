import Eligibility
import PublicHistory

set_option autoImplicit false

namespace Inv54.Current

open Inv51 Inv51.Storage Inv54 Inv54.Eligibility
open Inv18.PublicView (Bound Clearing readScalars previewFinalization expected expected_fill represented_preview)
open Inv18.PublicHistory (readBid)
open Inv54.BidPrefix (Represents rootId add256)

/-- `earlyRefundAttoEth(bidId)` of the current `SecurityPoolRepairAuction` on one storage
    snapshot. The flags, row and terms are storage reads; the inventory is clone word 4.
    The division by the bid minimum precedes `_bidPrefix` and panics on zero, and the
    refund product is checked. -/
def quoteAt (base : MappingBase) (bound : Bound) (memory : Memory) (id : Id) : Option Nat := do
  let row := readBid base memory id
  let view := readScalars bound memory
  if view.finalized || row.owner == 0 || row.settled then return 0
  if row.minimum = 0 then none
  else
    let ahead ← Inv54.BidPrefix.run base memory id 137 (rootId memory) 0
    if ahead < min view.targetLots.toNat (view.inventoryAttoRep.toNat / row.minimum) then return 0
    else add256 0 (row.lots * view.lotAttoEth.toNat)

/-- The filled lots `previewBid(bidId)` reports when the recorded clearing fills `filled`
    lots: `_acceptedPrefix(before + lots) - _acceptedPrefix(before)`, with the checked
    addition. -/
def fillAt (base : MappingBase) (memory : Memory) (id : Id) (filled : Nat) : Option Nat := do
  let ahead ← Inv54.BidPrefix.run base memory id 137 (rootId memory) 0
  let through ← add256 ahead (readBid base memory id).lots
  return min through filled - min ahead filled

/-- One snapshot of an opened, unfinalized auction clone. The book is represented in
    storage and the scalar reads carry the terms fixed by the first successful `open`. -/
structure Snapshot (terms : Terms) (s : OpenBook) (base : MappingBase) (bound : Bound)
    (memory : Memory) : Prop where
  tree : Represents base memory (rootId memory) s.book.root.erase
  opened : (readScalars bound memory).opened = true
  fresh : (readScalars bound memory).finalized = false
  lotValue : (readScalars bound memory).lotAttoEth.toNat = terms.lotValue
  cap : (readScalars bound memory).targetLots.toNat = terms.originalCap
  inventory : (readScalars bound memory).inventoryAttoRep.toNat = terms.inventory
  grid : (readScalars bound memory).repGrid.toNat ≠ 0
  cashFits : terms.originalCap * terms.lotValue < 2^256

/-- The mapping row of one existing bid, read at the snapshot. -/
structure RowReads (s : OpenBook) (base : MappingBase) (memory : Memory) (id : Id) (bid : Bid) :
    Prop where
  owner : (readBid base memory id).owner.toNat = bid.owner
  minimum : (readBid base memory id).minimum = bid.minimum
  lots : (readBid base memory id).lots = bid.lots
  settled : (readBid base memory id).settled = s.settled id.toNat

private theorem packed_prefix {terms : Terms} {s : OpenBook} {base : MappingBase} {bound : Bound}
    {memory : Memory} {id : Id} {bid : Bid} (run : History terms empty s)
    (snap : Snapshot terms s base bound memory) (read : s.bids id.toNat = some bid) :
    Inv54.BidPrefix.run base memory id 137 (rootId memory) 0 =
      some (rank (bid.entry id.toNat) s.entries) :=
  Inv54.BidPrefix.represented_prefix
    (Inv18.Book.StorageRows.admission_facts run.extension).1 snap.tree _
    ((run.reached.rows _ _ _).mpr ⟨bid, read, rfl, rfl⟩) id rfl 137 (by decide)

private theorem filter_demand_le (keep : Entry → Bool) (entries : List Entry) :
    demand (entries.filter keep) ≤ demand entries := by
  induction entries with
  | nil => simp [demand]
  | cons head tail ih =>
    by_cases kept : keep head = true
    · simp only [List.filter_cons_of_pos kept, demand, List.map_cons, List.sum_cons] at ih ⊢
      omega
    · simp only [List.filter_cons_of_neg kept, demand, List.map_cons, List.sum_cons] at ih ⊢
      omega

/-- A member's lots and the lots ranked before it are disjoint parts of the book. -/
private theorem rank_add_lots (target : Entry) (entries : List Entry) (member : target ∈ entries) :
    rank target entries + target.2.2 ≤ demand entries := by
  induction entries with
  | nil => simp at member
  | cons head tail ih =>
    have tailBound := filter_demand_le (fun b => decide (precedes b target)) tail
    unfold rank demand at tailBound ⊢
    rcases List.mem_cons.mp member with same | rest
    · subst same
      have self : ¬ precedes target target := before_irrefl _ _
      rw [List.filter_cons_of_neg (by simp [self])]
      simp only [List.map_cons, List.sum_cons]
      omega
    · have inner := ih rest
      unfold rank demand at inner
      by_cases earlier : precedes head target
      · rw [List.filter_cons_of_pos (by simp [earlier])]
        simp only [List.map_cons, List.sum_cons]
        omega
      · rw [List.filter_cons_of_neg (by simp [earlier])]
        simp only [List.map_cons, List.sum_cons]
        omega

private theorem through_fits {terms : Terms} {s : OpenBook} {key : Nat} {bid : Bid}
    (run : History terms empty s) (read : s.bids key = some bid) :
    rank (bid.entry key) s.entries + bid.lots < 2^256 := by
  have facts := run.reached
  have member : bid.entry key ∈ s.entries := (facts.rows _ _ _).mpr ⟨bid, read, rfl, rfl⟩
  have bound := rank_add_lots _ _ member
  obtain ⟨_, t, root, _, _, _, _, _, weight⟩ := facts.tree
  have entries : s.entries = t.entries := by
    simp only [OpenBook.entries, root, (encoded_metadata t).1]
  rw [entries, Inv18.LotAt.demand_entries] at bound
  rw [entries]
  have : t.weight < 2^256 := Nat.lt_of_le_of_lt weight (by decide)
  simp only [Bid.entry] at bound ⊢
  omega

/-- The storage evaluation of `earlyRefundAttoEth` is the logical open quote. -/
theorem quote_readback {terms : Terms} {s : OpenBook} {base : MappingBase} {bound : Bound}
    {memory : Memory} {id : Id} {bid : Bid} (run : History terms empty s)
    (snap : Snapshot terms s base bound memory) (read : s.bids id.toNat = some bid)
    (row : RowReads s base memory id bid) (owner : bid.owner ≠ 0)
    (unsettled : s.settled id.toNat = false) :
    quoteAt base bound memory id = quote terms s id.toNat := by
  have nonzero : (readBid base memory id).owner ≠ 0#160 := by
    intro missing
    exact owner (row.owner.symm.trans (congrArg BitVec.toNat missing))
  have ⟨price, _, escrow⟩ := run.reached.admitted _ _ read
  have fits := Nat.lt_of_le_of_lt escrow (by decide : lotLimit < 2^256)
  have logical := (allocation_threshold run.reached read terms.originalCap 0).1
  simp only [quoteAt, quote, read, row.minimum, row.lots, row.settled, unsettled,
    snap.fresh, snap.cap, snap.lotValue, snap.inventory, packed_prefix run snap read, logical]
  simp [owner, nonzero, Nat.ne_of_gt price, openRefund, capacity, Bid.entry, add256, fits]
  split <;> rfl

/-- `previewFinalization(cap, floor)` succeeds for every cap up to the original raise
    limit and every grid-aligned floor, and fills the logical close count. -/
theorem close_count {terms : Terms} {s : OpenBook} {base : MappingBase} {bound : Bound}
    {memory : Memory} (run : History terms empty s) (snap : Snapshot terms s base bound memory)
    (cap floor : Word) (within : cap.toNat ≤ terms.originalCap)
    (aligned : floor.toNat % (readScalars bound memory).repGrid.toNat = 0) :
    ∃ result, previewFinalization base bound memory cap floor 138 = some result ∧
      result.filledLots = closeCount s.book.root cap.toNat terms.inventory floor.toNat := by
  have reachable := (Inv18.Book.StorageRows.admission_facts run.extension).1
  have height := (Inv51.catalogue reachable).2.2
  obtain ⟨preview, feasible, _⟩ := represented_preview run.extension snap.tree cap floor 138
    snap.fresh snap.opened (by rw [snap.cap]; exact within) snap.grid aligned
    (by rw [snap.cap, snap.lotValue]; exact snap.cashFits) (by omega)
  refine ⟨_, preview, ?_⟩
  rw [expected_fill, snap.inventory]
  unfold closeCount
  by_cases zero : cap.toNat = 0
  · have limit := feasible.2.1
    rw [snap.inventory] at limit
    simp only [zero, ↓reduceIte] at limit ⊢
    omega
  · simp [zero]

/-- `previewBid`'s fill at a clearing that fills the logical close count is the
    logical allocation. -/
theorem fill_readback {terms : Terms} {s : OpenBook} {base : MappingBase} {bound : Bound}
    {memory : Memory} {id : Id} {bid : Bid} (run : History terms empty s)
    (snap : Snapshot terms s base bound memory) (read : s.bids id.toNat = some bid)
    (row : RowReads s base memory id bid) (cap floor : Nat) :
    fillAt base memory id (closeCount s.book.root cap terms.inventory floor) =
      some (allocation terms s (bid.entry id.toNat) cap floor) := by
  have fits := through_fits run read
  simp only [Bid.entry] at fits
  simp [fillAt, packed_prefix run snap read, row.lots, add256, fits, allocation, closeFill,
    Bid.entry]

/-- INV-54 on the public reads of the current auction. For an existing, unsettled bid of
    an opened, unfinalized auction, `earlyRefundAttoEth` is positive exactly when the bid
    receives zero lots at `previewFinalization(targetLots, 0)`. Once positive, every later
    open snapshot on a history extending this one — more bids, refunds — gives the bid
    zero lots at every raise limit up to `targetLots` and every grid-aligned floor. -/
theorem public_catalogue {terms : Terms} {s : OpenBook} {base : MappingBase} {bound : Bound}
    {memory : Memory} {id : Id} {bid : Bid}
    (run : History terms empty s) (snap : Snapshot terms s base bound memory)
    (read : s.bids id.toNat = some bid) (row : RowReads s base memory id bid)
    (owner : bid.owner ≠ 0) (unsettled : s.settled id.toNat = false) :
    ∃ amount result lots, quoteAt base bound memory id = some amount ∧
      previewFinalization base bound memory (readScalars bound memory).targetLots 0 138 = some result ∧
      fillAt base memory id result.filledLots = some lots ∧ (0 < amount ↔ lots = 0) ∧
      ∀ t, History terms s t → ∀ later : Memory, Snapshot terms t base bound later →
        RowReads t base later id bid → ∀ cap floor : Word, cap.toNat ≤ terms.originalCap →
          floor.toNat % (readScalars bound later).repGrid.toNat = 0 → 0 < amount →
          ∃ closed, previewFinalization base bound later cap floor 138 = some closed ∧
            fillAt base later id closed.filledLots = some 0 := by
  obtain ⟨amount, quoted, _, exactEligibility, _, _⟩ := Inv54.Eligibility.catalogue run .refl read owner unsettled
  obtain ⟨result, preview, count⟩ := close_count run snap (readScalars bound memory).targetLots 0
    (Nat.le_of_eq snap.cap) (by simp)
  rw [snap.cap] at count
  refine ⟨amount, result, _, (quote_readback run snap read row owner unsettled).trans quoted,
    preview, by rw [count]; exact fill_readback run snap read row _ _, exactEligibility, ?_⟩
  intro t later laterMemory closing closingRow cap floor smaller aligned positive
  have laterRun := run.append later
  have laterRead := ((later.facts run.reached).2 _ _ read).1
  obtain ⟨closed, closedPreview, closedCount⟩ := close_count laterRun closing cap floor smaller aligned
  obtain ⟨_, otherQuote, _, exactLater, persists, _⟩ := Inv54.Eligibility.catalogue run later read owner unsettled
  have amounts := Option.some.inj (quoted.symm.trans otherQuote)
  refine ⟨closed, closedPreview, ?_⟩
  rw [closedCount, fill_readback laterRun closing laterRead closingRow]
  exact congrArg some (persists (exactLater.mp (amounts ▸ positive)) cap.toNat floor.toNat smaller)

end Inv54.Current

#print axioms Inv54.Current.quote_readback
#print axioms Inv54.Current.close_count
#print axioms Inv54.Current.fill_readback
#print axioms Inv54.Current.public_catalogue
