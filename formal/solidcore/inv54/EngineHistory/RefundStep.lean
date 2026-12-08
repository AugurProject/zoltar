import AdmissionWrites

set_option autoImplicit false
set_option maxRecDepth 8192

namespace Inv54.EngineHistory

open Inv51 Inv51.Storage Inv51.Insertion Inv18.PublicHistory Inv18.PublicView
open Inv54.QuoteCut
open Inv54.OpeningWrites (ownerCell)
open Inv54.QuoteRead (mappingBase)
open Inv54.BidPrefix (add256)

def settle (m : Memory) (key : Word) (withdrawn : Nat) : Memory :=
  writeWord (writeField m (ownerCell mappingBase key) settledField 1) 7
    (BitVec.ofNat 256 withdrawn)

/-- The open Solidity branch, after ABI decoding and before the external send.
The checked quote uses the same full-width key as the settled store. -/
def openRefund (m : Memory) (key : Word) (caller recipient : BitVec 160) :
    Option RefundWrites :=
  if fullOwner mappingBase m key ≠ caller ∨ Inv54.QuoteRead.settled m key ∨
      recipient = 0 ∨ (readScalars m).finalized then none
  else
    (Inv54.QuoteRead.execute m key (Inv54.QuoteRead.packedPrefix m)).bind fun amount =>
      if amount = 0 then none
      else (add256 (scalar m withdrawnField) amount).map fun withdrawn => ⟨amount, withdrawn⟩

theorem refund_selected {m : Memory} {key : Word} {caller recipient : BitVec 160}
    {writes : RefundWrites} (ok : openRefund m key caller recipient = some writes) :
    fullOwner mappingBase m key ≠ 0 := by
  intro absent
  unfold openRefund at ok
  split at ok
  · contradiction
  · simp [Inv54.QuoteRead.execute, Inv54.QuoteRead.blocked, Inv54.QuoteRead.owner, absent] at ok

theorem refund_quote {m : Memory} {key : Word} {caller recipient : BitVec 160}
    {writes : RefundWrites} (ok : openRefund m key caller recipient = some writes) :
    Inv54.QuoteRead.execute m key (Inv54.QuoteRead.packedPrefix m) = some writes.amount ∧
    0 < writes.amount := by
  unfold openRefund at ok
  split at ok
  · contradiction
  · cases h : Inv54.QuoteRead.execute m key (Inv54.QuoteRead.packedPrefix m) with
    | none => simp [h] at ok
    | some amount =>
      simp only [h, Option.bind_some] at ok
      split at ok
      · contradiction
      · rename_i nz
        cases sum : add256 (scalar m withdrawnField) amount with
        | none => simp [sum] at ok
        | some n =>
          simp only [sum, Option.map_some, Option.some.injEq] at ok
          subst writes
          exact ⟨rfl, Nat.pos_of_ne_zero nz⟩

theorem refund_model (m : Memory) (id : Id) (caller recipient : BitVec 160) :
    openRefund m (fullId id) caller recipient = refundWrites mappingBase m id caller recipient := by
  have settled : Inv54.QuoteRead.settled m (fullId id) =
      (readBid mappingBase m id).settled := by
    simp [Inv54.QuoteRead.settled, Inv54.QuoteRead.bidWord, readBid, bidField, bidCell, fullId, settledField]
  rw [openRefund, fullOwner_key, settled, Inv54.QuoteRead.execute_quoteAt]
  unfold refundWrites
  by_cases guards : (readBid mappingBase m id).owner = caller ∧
      (readBid mappingBase m id).settled = false ∧ recipient ≠ 0 ∧
      (readScalars m).finalized = false
  · obtain ⟨owner, unspent, dest, fresh⟩ := guards
    have guard : ¬((readBid mappingBase m id).owner ≠ caller ∨
        (readBid mappingBase m id).settled = true ∨ recipient = 0 ∨
        (readScalars m).finalized = true) :=
      not_or.mpr ⟨fun h => h owner, not_or.mpr ⟨by rw [unspent]; decide,
        not_or.mpr ⟨dest, by rw [fresh]; decide⟩⟩⟩
    rw [ite_eq_right guard]
    by_cases zero : (readBid mappingBase m id).owner = 0
    · simp [Inv54.CommittedHistory.quoteAt, zero, fresh]
    · have blocked : ((readScalars m).finalized || (readBid mappingBase m id).owner == 0 ||
          (readBid mappingBase m id).settled) = false := by
        rw [fresh, unspent, beq_eq_false_iff_ne.mpr zero]
        rfl
      unfold Inv54.CommittedHistory.quoteAt
      rw [ite_eq_right (fun h => Bool.noConfusion (h.symm.trans blocked))]
      by_cases minZero : (readBid mappingBase m id).minimum = 0
      · simp [minZero]
      · have positive := Nat.pos_of_ne_zero minZero
        rw [ite_eq_right minZero, ite_eq_left ⟨owner, unspent, dest, fresh, zero, positive⟩]
        cases ahead : Inv54.BidPrefix.run mappingBase m id 137 (Inv54.BidPrefix.rootId m) 0 with
        | none => rfl
        | some n =>
          let capacity := min (readScalars m).targetLots.toNat
            ((readScalars m).inventoryAttoRep.toNat / (readBid mappingBase m id).minimum)
          let amount := (readBid mappingBase m id).lots * (readScalars m).lotAttoEth.toNat
          change (if n < capacity then some 0 else add256 0 amount).bind (fun a =>
            if a = 0 then none else (add256 (scalar m withdrawnField) a).map fun w => RefundWrites.mk a w) =
            if capacity ≤ n ∧ 0 < amount ∧ amount < 2^256 then
              (add256 (scalar m withdrawnField) amount).map fun w => RefundWrites.mk amount w
            else none
          by_cases within : n < capacity
          · rw [ite_eq_left within, ite_eq_right (fun h => (Nat.not_le_of_lt within) h.1)]
            rfl
          · rw [ite_eq_right within]
            by_cases fits : amount < 2^256
            · have bound := Nat.le_of_not_gt within
              rw [show add256 0 amount = some amount by simp only [add256, Nat.zero_add, ite_eq_left fits]]
              simp only [Option.bind_some, bound, fits, and_true, true_and, Nat.pos_iff_ne_zero]
              by_cases zeroAmount : amount = 0 <;> simp [zeroAmount]
            · rw [show add256 0 amount = none by simp only [add256, Nat.zero_add, ite_eq_right fits],
                ite_eq_right (fun h => fits h.2.2)]
              rfl
  · have stopped : (readBid mappingBase m id).owner ≠ caller ∨
        (readBid mappingBase m id).settled = true ∨ recipient = 0 ∨
        (readScalars m).finalized = true := by
      by_contra h
      push Not at h
      exact guards ⟨h.1, by simpa using h.2.1, h.2.2.1, by simpa using h.2.2.2⟩
    rw [ite_eq_left stopped, ite_eq_right (fun h => guards ⟨h.1, h.2.1, h.2.2.1, h.2.2.2.1⟩)]

private theorem owner_store (m : Word) :
    readField ownerField (replaceField settledField m 1) = readField ownerField m := by
  apply BitVec.eq_of_getLsbD_eq
  intro bit bound
  change bit < 160 at bound
  simp only [ownerField, readField, BitVec.getLsbD_extractLsb', Nat.zero_add]
  rw [replace_bit _ _ _ _ (by omega)]
  simp [settledField, bound, show ¬160 ≤ bit by omega]

private theorem settled_store (m : Word) :
    readField settledField (replaceField settledField m 1) = 1 := by
  apply BitVec.eq_of_getLsbD_eq
  intro bit bound
  change bit < 8 at bound
  simp only [settledField, readField, BitVec.getLsbD_extractLsb', bound, decide_true, Bool.true_and]
  -- The unfolded field literal matches `settledField` only after unfolding.
  erw [replace_bit settledField m 1 (160 + bit) (by omega)]
  simp [settledField, show 160 + bit < 168 by omega]

theorem settle_frame (m : Memory) (key : Word) (withdrawn : Nat)
    (cell : Word) (header : cell ≠ ownerCell mappingBase key) (cash : cell ≠ 7) :
    settle m key withdrawn cell = m cell := by
  unfold settle writeWord
  rw [ite_eq_right cash]
  exact writeField_elsewhere _ _ _ _ _ header

theorem settle_owner {m : Memory} {key other : Word} {withdrawn : Nat}
    (apart : ownerCell mappingBase other ≠ 7) :
    fullOwner mappingBase (settle m key withdrawn) other = fullOwner mappingBase m other := by
  change readField ownerField (settle m key withdrawn (ownerCell mappingBase other)) =
    readField ownerField (m (ownerCell mappingBase other))
  by_cases same : ownerCell mappingBase other = ownerCell mappingBase key
  · unfold settle writeWord
    rw [ite_eq_right apart, same, writeField_here, owner_store]
  · rw [settle_frame _ _ _ _ same apart]

theorem settle_header {m : Memory} {key : Word} {withdrawn : Nat}
    (apart : ownerCell mappingBase key ≠ 7) :
    settle m key withdrawn (ownerCell mappingBase key) =
      replaceField settledField (m (ownerCell mappingBase key)) 1 := by
  unfold settle writeWord
  rw [ite_eq_right apart, writeField_here]

theorem settle_selected {m : Memory} {key : Word} {withdrawn : Nat}
    (apart : ownerCell mappingBase key ≠ 7) :
    readField settledField (settle m key withdrawn (ownerCell mappingBase key)) = 1 := by
  rw [settle_header apart, settled_store]

private theorem id_cell (id : Id) : ownerCell mappingBase (fullId id) = bidCell mappingBase id 0 := by
  simp [ownerCell, bidCell, fullId]

private theorem refundNodes {m : Memory} {key : Word} {n : Nat}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase key)
    (id : Id) : decodeNode mappingBase (settle m key n) id = decodeNode mappingBase m id := by
  have lane (s : Nat) (hs : s < 3) : settle m key n (nodeCell mappingBase id s) =
      m (nodeCell mappingBase id s) :=
    settle_frame _ _ _ _ (addresses.keyNodes id s hs).symm
      (addresses.scalarNodes 7 (by decide) id s hs).symm
  simp only [decodeNode, lane 0 (by decide), lane 1 (by decide), lane 2 (by decide)]

private theorem refundBidLane {m : Memory} {id : Id} {n : Nat}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase (fullId id))
    (other : Id) (s : Nat) (hs : s < 3) (hne : other ≠ id ∨ s ≠ 0) :
    settle m (fullId id) n (bidCell mappingBase other s) = m (bidCell mappingBase other s) := by
  apply settle_frame
  · rw [id_cell]
    exact addresses.narrow.bids other id s 0 hs (by decide) hne
  · exact (addresses.scalarBids 7 other s (by decide) hs).symm

theorem refund_rep {m : Memory} {id : Id} {n : Nat} {book : Auction}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase (fullId id))
    (rep : AuctionRep mappingBase m book) :
    AuctionRep mappingBase (settle m (fullId id) n) book := by
  let after := settle m (fullId id) n
  have scalarFrame (s : Word) (hs : s.toNat ≤ 18) (ne : s ≠ 7) : after s = m s :=
    settle_frame _ _ _ _ (addresses.keyScalars s hs).symm ne
  have nodes (other : Id) : decodeNode mappingBase after other = decodeNode mappingBase m other :=
    refundNodes addresses other
  have lane (other : Id) (s : Nat) (hs : s < 3) (ne : s ≠ 0) :
      after (bidCell mappingBase other s) = m (bidCell mappingBase other s) :=
    refundBidLane addresses other s hs (.inr ne)
  have tree {cursor : Id} {t : Stored} (old : Rep mappingBase m cursor t) :
      Rep mappingBase after cursor t := by
    induction old with
    | empty h w =>
      exact .empty (by simpa only [height, nodes] using h) (by simpa only [weight, nodes] using w)
    | @node j a h w l r lt rt live head left right offL offR apart il ir =>
      apply Rep.node live _ il ir offL offR apart
      simpa only [Head, entry, Insertion.price, bidWeight, bidLots,
        lane j 1 (by decide) (by decide), lane j 2 (by decide) (by decide), height, weight, child, nodes]
        using head
  change AuctionRep mappingBase after book
  refine ⟨?_, ?_, fun i hi => by simpa only [child, nodes] using rep.unused i hi⟩
  · simpa only [counter, scalarFrame countCell (by decide) (by decide)] using rep.count
  · change Rep mappingBase after (readField rootField (after rootCell)) book.root
    rw [scalarFrame rootCell (by decide) (by decide)]
    exact tree rep.tree

theorem refund_snapshot {m : Memory} {id : Id} {n : Nat} {book : Auction}
    {terms : Inv54.Lifecycle.Terms}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase (fullId id))
    (snap : Snapshot terms mappingBase m book) :
    Snapshot terms mappingBase (settle m (fullId id) n) book := by
  let after := settle m (fullId id) n
  have lane (s : Word) (hs : s.toNat ≤ 18) (ne : s ≠ 7) : after s = m s :=
    settle_frame _ _ _ _ (addresses.keyScalars s hs).symm ne
  have nodes (other : Id) : decodeNode mappingBase after other = decodeNode mappingBase m other :=
    refundNodes addresses other
  have row (i : Id) (s : Nat) (hs : s < 3) (hne : s ≠ 0) :
      after (bidCell mappingBase i s) = m (bidCell mappingBase i s) :=
    refundBidLane (m := m) (n := n) addresses i s hs (.inr hne)
  have tree (t : Tree) (i : Id) (h : Inv54.BidPrefix.Represents mappingBase m i t) :
      Inv54.BidPrefix.Represents mappingBase after i t := by
    induction t generalizing i with
    | empty => simpa only [Inv54.BidPrefix.Represents, Inv54.BidPrefix.rawLots, nodes] using h
    | node key p lots l r il ir =>
      obtain ⟨nz, keyEq, priceEq, weightEq, cache, left, right⟩ := h
      refine ⟨nz, keyEq, ?_, ?_, ?_, ?_, ?_⟩
      · simpa only [Inv54.BidPrefix.price, Inv54.BidPrefix.bidMinimumField,
          row i 2 (by decide) (by decide)] using priceEq
      · simpa only [bidWeight, bidLots,
          row i 1 (by decide) (by decide)] using weightEq
      · simpa only [Inv54.BidPrefix.rawLots, nodes] using cache
      · simpa only [Inv54.BidPrefix.leftId, nodes] using il _ left
      · simpa only [Inv54.BidPrefix.rightId, nodes] using ir _ right
  change Snapshot terms mappingBase after book
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · have root : Inv54.BidPrefix.rootId after = Inv54.BidPrefix.rootId m :=
      congrArg (readField Inv54.BidPrefix.rootField) (lane 18 (by decide) (by decide))
    rw [root]
    exact tree _ _ snap.tree
  · change (readField countField (after 8)).toNat = book.bidCount
    rw [lane 8 (by decide) (by decide)]
    exact snap.count
  · exact ⟨(congrArg BitVec.toNat (lane 0 (by decide) (by decide))).trans snap.termsMatch.deadline,
      (congrArg BitVec.toNat (lane 1 (by decide) (by decide))).trans snap.termsMatch.lotValue,
      (congrArg BitVec.toNat (lane 2 (by decide) (by decide))).trans snap.termsMatch.cap,
      (congrArg BitVec.toNat (lane 3 (by decide) (by decide))).trans snap.termsMatch.inventory,
      (congrArg BitVec.toNat (lane 5 (by decide) (by decide))).trans snap.termsMatch.grid⟩
  · change decide (readField ⟨9, 0, 8⟩ (after 9) ≠ 0) = false
    rw [lane 9 (by decide) (by decide)]
    exact snap.fresh
  · rw [← fullOwner_key]
    have zero := snap.zeroOwner
    rw [← fullOwner_key] at zero
    have apart : ownerCell mappingBase (fullId 0) ≠ 7 := by
      rw [id_cell]
      exact (addresses.scalarBids 7 0 0 (by decide) (by decide)).symm
    exact (settle_owner apart).trans zero

theorem refund_payment {m : Memory} {id : Id} {caller recipient : BitVec 160}
    {writes : RefundWrites} {auction : AuctionBinding} {occurrence : Nat} {paid : CommittedRefunds}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase (fullId id))
    (ok : openRefund m (fullId id) caller recipient = some writes)
    (transfer : paid auction ⟨occurrence, id, recipient, writes.amount⟩) :
    Payment auction mappingBase paid occurrence m (settle m (fullId id) writes.withdrawn)
      id caller recipient writes := by
  have model := (refund_model m id caller recipient) ▸ ok
  have fit : writes.withdrawn < 2^256 := by
    unfold openRefund at ok
    split at ok
    · contradiction
    · cases h : Inv54.QuoteRead.execute m (fullId id) (Inv54.QuoteRead.packedPrefix m) with
      | none => simp [h] at ok
      | some amount =>
        simp only [h, Option.bind_some] at ok
        split at ok
        · contradiction
        · simp only [add256] at ok
          split at ok
          · rename_i hfit
            rw [Option.map_some] at ok
            cases ok
            exact hfit
          · contradiction
  refine ⟨model, ?_, ?_, transfer, ?_, ?_, ?_⟩
  · have bit := settle_selected (m := m) (withdrawn := writes.withdrawn)
      (addresses.keyScalars 7 (by decide))
    simpa [id_cell, readBid, bidField, settledField] using
      (show (readField settledField (settle m (fullId id) writes.withdrawn
        (ownerCell mappingBase (fullId id))) != 0) = true by rw [bit]; decide)
  · simpa [scalar, withdrawnField, settle, writeWord, readField] using fit
  · change (readField depositedField (settle m (fullId id) writes.withdrawn 6)).toNat =
      (readField depositedField (m 6)).toNat
    rw [settle_frame _ _ _ _ (addresses.keyScalars 6 (by decide)).symm (by decide)]
  · intro other
    rw [← fullOwner_key, ← fullOwner_key]
    apply settle_owner
    rw [id_cell]
    exact (addresses.scalarBids 7 other 0 (by decide) (by decide)).symm
  · intro other ne
    simp only [readBid, bidField, settledField, refundBidLane addresses other 0 (by decide) (.inl ne)]

theorem refund_sentinel {m : Memory} {key : Word} {n : Nat}
    (addresses : Inv54.AdmissionWrites.SeparationAt mappingBase key) :
    Inv54.BidPrefix.leftId mappingBase (settle m key n) 0 = Inv54.BidPrefix.leftId mappingBase m 0 ∧
    Inv54.BidPrefix.rightId mappingBase (settle m key n) 0 = Inv54.BidPrefix.rightId mappingBase m 0 := by
  simp only [Inv54.BidPrefix.leftId, Inv54.BidPrefix.rightId, refundNodes addresses 0, and_self]

end Inv54.EngineHistory

#print axioms Inv54.EngineHistory.refund_selected
#print axioms Inv54.EngineHistory.refund_quote
#print axioms Inv54.EngineHistory.refund_model
#print axioms Inv54.EngineHistory.settle_frame
#print axioms Inv54.EngineHistory.settle_header
#print axioms Inv54.EngineHistory.settle_selected
#print axioms Inv54.EngineHistory.settle_owner
#print axioms Inv54.EngineHistory.refund_rep
#print axioms Inv54.EngineHistory.refund_snapshot
#print axioms Inv54.EngineHistory.refund_payment
#print axioms Inv54.EngineHistory.refund_sentinel
