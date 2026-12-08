import Exports
import Accounting

namespace Inv09.RetirementAccounting

open PositionStorage ReadyRead ReservationHistory

private def empty : Store := fun _ => 0
private def unaffected : Store := applyWrites empty (allocateWrites 1 1 1 0 8 0)
private def queued : Store := applyWrites unaffected (allocateWrites 2 2 2 2 10 7)
private def debited : Store := applyWrites queued (debitWrites queued 2 5)
private def split : Store := applyWrites debited (splitAllocation queued 2 3 3 3 5 3)

private theorem unaffectedCall : DecodedCall empty unaffected :=
  .create (id := 1) (by decide) ⟨rfl, rfl, by decide, by decide, by decide⟩
    (.run [] rfl (by simp [KeepsSlot, Avoids]) (by
      intro other apart
      simp [Avoids, allocateWrites, slotWords, slotDataWords, empty, nodeOf, reservedSlot, Ne.symm apart])
      (by simp [KeepsSlot, Avoids]))

private theorem queuedCall : DecodedCall unaffected queued :=
  .importPosition (id := 2) (batch := 2) (k := 10) (target := 7) (by decide)
    ⟨by decide, by decide, by decide, by decide, by decide⟩
    (.run [] rfl (by simp [KeepsSlot, Avoids]) (by
      intro other apart
      by_cases first : other = 1
      · subst other
        simp [Avoids, unaffected, allocateWrites, slotWords, slotDataWords, nodeOf, reservedSlot, applyWrites, write]
      · simp [Avoids, unaffected, allocateWrites, slotWords, slotDataWords, empty, nodeOf, reservedSlot,
          Ne.symm apart, first, applyWrites, write]
        omega)
      (by simp [KeepsSlot, Avoids]))

private theorem splitCall : DecodedCall queued split :=
  .split (source := 2) (receiver := 3) (moved := 5) (minimum := 3)
    (mid := debited) (by decide)
    ⟨by decide, rfl⟩ ⟨by decide, by decide, by decide, by decide, by decide⟩
    (by decide) (by decide)
    (.run [] rfl (by simp [KeepsSlot, Avoids]) (by
      intro other apart
      have edits : debitWrites queued 2 5 =
          [(.node 2 Layout.commitment, 5), (.node 2 Layout.retained, 5),
           (.node 2 Layout.retained, 0), (.position 2 Layout.ownerBatch, 2),
           (reservedSlot 2, 0)] := by decide
      rw [edits]
      by_cases first : other = 1
      · subst other
        simp [Avoids, queued, unaffected, allocateWrites, slotWords, slotDataWords, nodeOf, reservedSlot, applyWrites, write]
      · simp [Avoids, queued, unaffected, allocateWrites, slotWords, slotDataWords, empty, nodeOf, reservedSlot,
          apart, Ne.symm apart, first, applyWrites, write]
        omega)
      (by simp [KeepsSlot, Avoids]))
    (.run [] rfl (by simp [KeepsSlot, Avoids]) (by
      intro other apart
      have edits : splitAllocation queued 2 3 3 3 5 3 = allocateWrites 3 3 3 2 5 0 := by decide
      rw [edits]
      have binding : nodeOf debited other = nodeOf queued other := by
        have edits : debitWrites queued 2 5 =
            [(.node 2 Layout.commitment, 5), (.node 2 Layout.retained, 5),
             (.node 2 Layout.retained, 0), (.position 2 Layout.ownerBatch, 2),
             (reservedSlot 2, 0)] := by decide
        unfold debited
        rw [edits]
        simp [nodeOf, applyWrites, write, Layout.binding, Layout.ownerBatch, reservedSlot]
      rw [binding]
      by_cases first : other = 1
      · subst other
        simp [Avoids, queued, unaffected, allocateWrites, slotWords, slotDataWords, nodeOf, reservedSlot, applyWrites, write]
      · by_cases source : other = 2
        · subst other
          simp [Avoids, queued, unaffected, allocateWrites, slotWords, slotDataWords, nodeOf, reservedSlot, applyWrites, write]
        · simp [Avoids, queued, unaffected, allocateWrites, slotWords, slotDataWords, empty, nodeOf, reservedSlot,
            Ne.symm apart, first, source, applyWrites, write]
          omega)
      (by simp [KeepsSlot, Avoids]))

/-- Raw excess is 2. The minimum resets the receiver target to zero, while
reinsertion separately clears the saturated source target and batch. -/
theorem queued_split_minimum :
    CommittedStore split ∧
    decodedSlot split 2 = ⟨0, 5, 0, 0, false⟩ ∧
    decodedSlot split 3 = ⟨2, 5, 0, 5, false⟩ ∧
    decodedSlot split 1 = decodedSlot queued 1 ∧
    decodedSlot split 1 = ⟨0, 8, 0, 0, false⟩ ∧
    (decodedSlot split 3).Accounted := by
  have genesis : CommittedStore empty := .initial (fun _ => rfl)
  have history := CommittedStore.success (.success (.success genesis unaffectedCall) queuedCall) splitCall
  exact ⟨history, rfl, rfl, rfl, rfl, history.accounted 3⟩

private def twoQueued : Store := applyWrites queued (allocateWrites 3 3 3 2 6 3)

private def fullDetach : SideWrites (nodeOf split 3) :=
  ⟨[(.node 3 Layout.packed, 3 + 2^96 + 2^120)], by simp [SideAddress]⟩

theorem full_retirement_order :
    let pre : SideWrites (nodeOf split 3) := ⟨[], by simp⟩
    let updates := [(2^62, 0)]
    let cleared := sync (retireEntry split 3 pre fullDetach) 3 0 updates
    let final := fullReadyRetire split 3 pre fullDetach updates
    reservation split 3 = 5 ∧ reservation cleared 3 = 0 ∧
    retiredByte (cleared (.node 3 Layout.packed)) = 0 ∧
    (fullReadyMark split 3 pre fullDetach updates).val = [(.node 3 Layout.packed, 3 + 2^96 + 2^112 + 2^120)] ∧
    retiredByte (final (.node (nodeOf final 3) Layout.packed)) = 1 ∧
    decodedSlot final 3 = ⟨2, 5, 0, 0, true⟩ ∧
    decodedSlot final 2 = decodedSlot split 2 :=
  ⟨rfl, rfl, rfl, rfl, full_ready_retired _ _ _ _ _, rfl, rfl⟩

theorem residual_retirement_order :
    let cleared := write queued (residualClear 2)
    reservation queued 2 = 3 ∧ reservation cleared 2 = 0 ∧
    (liveAccount cleared 2).2 = 10 ∧
    residualWrites queued 2 = [(reservedSlot 2, 0), (.node 2 Layout.commitment, 7),
      (.node 2 Layout.retained, 0), (.position 2 Layout.ownerBatch, 2)] ∧
    decodedSlot (applyWrites queued (residualWrites queued 2)) 2 = ⟨0, 7, 0, 0, false⟩ :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

theorem queued_transfer_order :
    transferWrites twoQueued 2 3 5 3 4 =
      [(reservedSlot 3, 0), (orderSlot 3, 4), (.node 2 Layout.commitment, 5),
        (.node 3 Layout.commitment, 11), (.node 2 Layout.retained, 5),
        (.node 3 Layout.retained, 5), (.node 2 Layout.retained, 0),
        (.position 2 Layout.ownerBatch, 2), (reservedSlot 2, 0), (reservedSlot 3, 6)] ∧
    decodedSlot (applyWrites twoQueued (transferPrefix twoQueued 2 3 5 4)) 3 = ⟨2, 11, 3, 0, false⟩ ∧
    decodedSlot (applyWrites twoQueued (transferWrites twoQueued 2 3 5 3 4)) 2 = ⟨0, 5, 0, 0, false⟩ ∧
    decodedSlot (applyWrites twoQueued (transferWrites twoQueued 2 3 5 3 4)) 3 = ⟨2, 11, 5, 6, false⟩ :=
  ⟨rfl, rfl, rfl, rfl⟩

section ImportFixture


private def firstPayload : Inv12.ExportInventory.Account := ⟨3, 10, 2, 7, 2^62⟩
private def secondPayload : Inv12.ExportInventory.Account := ⟨4, 8, 2, 2, 2^63⟩

private def firstInsertion : SideWrites 1 := ⟨[(.node 0 2, 1)], by simp [SideAddress]⟩
private def secondInsertion : SideWrites 2 := ⟨[(.node 0 2, 3)], by simp [SideAddress]⟩

private def firstImported : Store :=
  let inserted := importLeaf (incrementAllocation empty) 0 0 1 5 firstPayload (cohortRootOf empty firstPayload.batch) firstInsertion
  sync (assign inserted 1 firstPayload.order) 1 3 [(2^62, 3), (2^63, 3), (2^64, 3)]

private def secondAllocated : Store := incrementAllocation firstImported

private def secondInserted : Store :=
  importLeaf secondAllocated 1 1 3 5 secondPayload (cohortRootOf firstImported secondPayload.batch) secondInsertion

private def secondUpdates : BucketUpdates := [(2^63, 9), (2^64, 9)]

private def secondImported : Store :=
  sync (assign secondInserted 2 secondPayload.order) 2 6 secondUpdates

private def secondChildIndex : QueuedOrder.Index := QueuedOrder.create QueuedOrder.fresh 2 firstPayload.order

private theorem secondImportReceipt : ChildImport (fun _ => firstImported) (fun _ => secondAllocated)
    (fun _ => secondInserted) (fun _ => secondImported) 1 2 3 2 (fun _ _ => 2)
    secondChildIndex 1 5 secondPayload secondInsertion secondUpdates := by
  refine ⟨rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl, by decide, ?_, ?_, ?_, ?_, rfl⟩
  · intro w hw
    simp [secondInsertion] at hw
    subst w
    simp
  · intro w hw address
    simp [secondInsertion] at hw
    subst w
    simp at address
  · constructor <;> intro k <;> rfl
  · apply Sync.changed (by decide) (by decide) (by decide)
    exact .step (by decide) (by decide) (by decide)
      (.step (by decide) (by decide) (by decide) (.stop (by decide)))

theorem second_queued_import :
    batchOf firstImported 1 = 2 ∧ reservation firstImported 1 = 3 ∧
    lastPositionOf secondAllocated = 2 ∧ lastNodeOf secondAllocated = 2 ∧
    lastPositionOf secondImported = 2 ∧ lastNodeOf secondImported = 3 ∧
    nodeOf secondImported 2 = 2 ∧ retiredOf secondImported 2 = false ∧
    accountCommitment secondImported 2 = 8 ∧ targetOf secondImported 2 = 2 ∧
    batchOf secondImported 2 = 2 ∧ reservation secondImported 2 = 6 := by
  obtain ⟨position, leaf⟩ := secondImportReceipt.allocation_readbacks
  obtain ⟨finalPosition, branch⟩ := secondImportReceipt.final_allocation_readbacks
  obtain ⟨binding, live, commitment, target⟩ := secondImportReceipt.leaf_readbacks
  exact ⟨rfl, rfl, position, leaf, finalPosition, branch, binding, by simpa only [binding] using live,
    commitment, by simpa only [binding] using! target, secondImportReceipt.batch_readback, rfl⟩

end ImportFixture

section RejectedReadbacks

open SettledExports (Physical)
open Inv12.ExportInventory (Account ChoiceCall)

theorem wrong_child {s : Physical} {registry source} {call : ChoiceCall s}
    {ledger index owner payload}
    (wrong : index ≠ registry.indexOf (registry.ledgerOf (registry.childOf source call.outcome))) :
    ¬ ImportDelivery registry source call ledger index owner payload :=
  fun delivery => wrong (delivery.indexInstalled.trans
    (congrArg registry.indexOf delivery.ledgerInstalled))

/-- Keep the physical export, its ledger/index, and both cuts fixed while
substituting the source passed to child lookup. -/
theorem substituted_source {registry source replacement exported s store cutStorage}
    {cut : SettledExports.Cut cutStorage}
    (original : SourceExport registry source exported cut s store)
    (different : replacement ≠ source) :
    ¬ SourceExport registry replacement exported cut s store :=
  fun substituted => different (substituted.sourceObserved.symm.trans original.sourceObserved)

variable {before allocatedStore inserted final ledger index owner id installedPosition childIndex lastNode price
  payload insertion updates}

theorem wrong_id (wrong : id ≠ QueuedOrder.Index.lastId childIndex + 1) :
    ¬ ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates :=
  fun receipt => wrong receipt.allocated

theorem changed_target
    (changed : targetOf (final index) (nodeOf (final index) id) ≠ Account.remaining payload) :
    ¬ ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates :=
  fun receipt => changed receipt.leaf_readbacks.2.2.2

theorem wrong_opening_position
    (wrong : lastPositionOf (before index) ≠ QueuedOrder.Index.lastId childIndex) :
    ¬ ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates :=
  fun receipt => wrong receipt.openingPosition

theorem wrong_opening_node (wrong : lastNodeOf (before index) ≠ lastNode) :
    ¬ ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates :=
  fun receipt => wrong receipt.openingNode

theorem retired_import (retired : retiredOf (final index) (nodeOf (final index) id) = true) :
    ¬ ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates := by
  intro receipt
  rw [receipt.leaf_readbacks.2.1] at retired
  contradiction

end RejectedReadbacks
end Inv09.RetirementAccounting
