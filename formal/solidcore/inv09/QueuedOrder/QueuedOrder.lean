import Origin
import SettledExports

namespace Inv09.QueuedOrder

open Inv12.ExportInventory (Storage ChoiceCall settled_key)
open SettledExports (Physical Cut Suffix common_cut queuedExport fresh_import import_step)
open OrderHistory (OpenHistory Source imported_accounting)
open ReservationHistory (Assignment Sync assign sync order updated)
open ReadyRead (reservation)

/-- Decode the raw batch and order words at the boundary before export's
settlement. ChoiceCall supplies settlement and normalized payload readback. -/
structure Reads (index : Index) (physical : Physical) : Prop where
  batches : ∀ id, physical.batch id = index.batch id
  orders : ∀ id, physical.order id = index.key id

theorem export_order_readback {index : Index} {s : Physical}
    (origin : Reachable index) (reads : Reads index s) (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2) :
    call.settledSlot = s.slot call.owner ∧
      call.returned.order = index.key call.settledSlot ∧ 0 < call.returned.order := by
  have idLive : call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, zero])
  have nodeLive : s.node call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, idLive, Storage.accountOf, zero])
  have read := call.payloadRead
  simp only [ite_eq_right idLive, Storage.accountOf, ite_eq_right nodeLive] at read
  have batch : index.batch call.settledSlot ≠ 0 := by
    intro zero
    simp [read, reads.batches, zero] at queued
  have slot := settled_key call
  dsimp only [Storage.key] at slot
  split at slot
  · exact (idLive slot).elim
  · have key : call.returned.order = index.key call.settledSlot := by simp [read, reads.orders]
    exact ⟨slot, key, key.symm ▸ origin.ordered call.settledSlot batch⟩

theorem export_order_positive {index : Index} {s : Physical}
    (origin : Reachable index) (reads : Reads index s) (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2) :
    0 < call.returned.order :=
  (export_order_readback origin reads call queued).2.2

/-- At the allocated child ID, a queued import of this payload takes the
copy arm of _create. The watermark may already be higher. -/
theorem child_copies_order {index : Index} {s : Physical}
    (origin : Reachable index) (reads : Reads index s) (call : ChoiceCall s)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2) (child : Index) :
    (create child call.returned.batch call.returned.order).key (child.lastId + 1) =
      call.returned.order := by
  have batch : call.returned.batch ≠ 0 := by rcases queued with h | h <;> simp [h]
  exact ((create_readback child _ _).2.2 batch).trans
    (ite_eq_right (Nat.ne_of_gt (export_order_positive origin reads call queued)))

/-- Join the origin proof with the published common-cut freshness and
write readback, for a committed positive queued import. -/
theorem reachable_import {scope : Inv12.PendingHistory.Scope}
    {clearing : Inv12.PendingHistory.Clearing scope}
    {index : Index} {s cutStorage : Physical} {initial bids}
    (origin : Reachable index) (reads : Reads index s)
    (cut : Cut cutStorage) (suffix : Suffix clearing cutStorage initial s bids)
    (call : ChoiceCall s) (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    (positive : call.returned.remaining < call.returned.commitment)
    (childIndex : Index)
    {owners child points id updates}
    (history : OpenHistory cut.source owners child childIndex.watermark points)
    (allocated : id = childIndex.lastId + 1)
    (freshOwner : call.owner ∉ owners) (blank : order child id = 0)
    (written : Sync (assign child id call.returned.order) id
      (call.returned.commitment - call.returned.remaining) updates) :
    let amount := call.returned.commitment - call.returned.remaining
    let assigned := assign child id call.returned.order
    let next := sync assigned id amount updates
    0 < call.returned.order ∧ Assignment child id call.returned.order ∧
      (create childIndex call.returned.batch call.returned.order).key id = order next id ∧
      order next id = call.returned.order ∧ reservation next id = amount ∧
      OpenHistory cut.source (call.owner :: owners) next (max childIndex.watermark call.returned.order)
        (updated assigned points id amount) := by
  dsimp only
  let observed := queuedExport cut suffix.common call queued positive
  have same := (common_cut cut suffix.common call queued positive).2
  have readback := imported_accounting (s := child) (id := id) (updates := updates) observed
  change Sync (assign child id (Source.key cut.source call.owner)) id
    (call.returned.commitment - call.returned.remaining) updates →
    order (sync (assign child id (Source.key cut.source call.owner)) id
      (call.returned.commitment - call.returned.remaining) updates) id =
        Source.key cut.source call.owner ∧
    reservation (sync (assign child id (Source.key cut.source call.owner)) id
      (call.returned.commitment - call.returned.remaining) updates) id =
        call.returned.commitment - call.returned.remaining at readback
  rw [same] at readback
  have words := readback written
  have copies : (create childIndex call.returned.batch call.returned.order).key id =
      call.returned.order := by
    rw [allocated]
    exact child_copies_order origin reads call queued childIndex
  exact ⟨export_order_positive origin reads call queued,
    fresh_import cut suffix.common call queued positive history freshOwner blank,
    copies.trans words.1.symm, words.1, words.2,
    import_step cut suffix.common call queued positive history freshOwner blank written⟩

#print axioms export_order_readback
#print axioms export_order_positive
#print axioms child_copies_order
#print axioms reachable_import

end Inv09.QueuedOrder
