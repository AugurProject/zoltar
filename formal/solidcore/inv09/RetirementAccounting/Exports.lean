import Retained
import QueuedOrder

namespace Inv09.RetirementAccounting

open Inv12.ExportInventory (Storage ChoiceCall)
open PositionStorage ReadyRead ReservationHistory SettledExports

/-- View the export account and reservation map at one index boundary.
The node and owner are decoded once by the export projection. -/
def exportSlot (s : Physical) (store : Store) (id : Nat) : Slot :=
  let n := s.node id
  ⟨s.batch id, (s.leaf n).commitment, s.remaining n, reservation store id, (s.leaf n).retired⟩

theorem queued_payload_reduction {s : Physical} {store book}
    (committed : Committed book) (call : ChoiceCall s)
    (observed : book call.settledSlot = exportSlot s store call.settledSlot)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2) :
    call.returned.remaining < call.returned.commitment ∧
    reservation store call.settledSlot = call.returned.commitment - call.returned.remaining := by
  have idLive : call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, zero])
  have nodeLive : s.node call.settledSlot ≠ 0 := by
    intro zero
    exact call.coordinatorRep (by simp [call.payloadRead, idLive, Storage.accountOf, zero])
  have payload := call.payloadRead
  simp only [ite_eq_right idLive, Storage.accountOf, ite_eq_right nodeLive] at payload
  have notRetired : (s.leaf (s.node call.settledSlot)).retired = false := by
    cases status : (s.leaf (s.node call.settledSlot)).retired
    · rfl
    · exact (call.coordinatorRep (by simp [payload, status])).elim
  have hasBatch : s.batch call.settledSlot ≠ 0 := by
    intro zero
    simp [payload, zero] at queued
  have commitment : 0 < (s.leaf (s.node call.settledSlot)).commitment := by
    have nonzero : (s.accountOf call.settledSlot).commitment ≠ 0 := by
      have slot := Inv12.ExportInventory.settled_key call
      intro zero
      dsimp only [Storage.key] at slot
      split at slot
      · exact idLive slot
      · rename_i keep
        have matchId : call.settledSlot = s.slot call.owner := slot
        rw [← matchId] at keep
        exact keep (Or.inr zero)
    simpa [Storage.accountOf, nodeLive, notRetired, Nat.pos_iff_ne_zero] using nonzero
  have accounted := committed.accounted call.settledSlot
  rw [observed] at accounted
  have exactAmount := accounted ⟨notRetired, commitment, hasBatch⟩
  simpa [payload, notRetired, exportSlot] using exactAmount

/-- Supply the common cut's pointwise accounting link from the committed
retained-word writers. Owner-slot injectivity and the Fenwick representation
remain separate from the position-local induction. -/
def settledCut {s : Physical} {store : Store} {points book}
    (represented : ReservationHistory.Represents store points)
    (distinct : ∀ a b, s.slot a ≠ 0 → s.slot a = s.slot b → a = b)
    (committed : Committed book)
    (observed : ∀ id, book id = exportSlot s store id)
    (orderReads : ∀ id, order store id = s.order id) : SettledExports.Cut s where
  store := store
  points := points
  represented := represented
  distinct := distinct
  accounting := by
    intro owner r read
    let id := s.slot owner
    have nodeLive : s.node id ≠ 0 := by
      intro zero
      simp [observe, SettledExports.request, Storage.accountOf, id, zero] at read
    have notRetired : (s.leaf (s.node id)).retired = false := by
      cases status : (s.leaf (s.node id)).retired
      · rfl
      · simp [observe, SettledExports.request, Storage.accountOf, id, nodeLive, status] at read
    simp only [observe, SettledExports.request, Storage.accountOf, id, ite_eq_right nodeLive,
      notRetired, Bool.false_eq_true, ite_false] at read
    split at read
    · simp at read
    · rename_i live
      simp only [Option.some.injEq] at read
      subst r
      have accounted := committed.accounted id
      rw [observed] at accounted
      have strict : s.remaining (s.node id) < (s.leaf (s.node id)).commitment := by
        simpa [id, Nat.not_le] using (not_or.mp (not_or.mp live).2).2
      have amount := accounted ⟨notRetired, by
        change 0 < (s.leaf (s.node id)).commitment
        omega, (not_or.mp (not_or.mp live).2).1⟩
      exact ⟨orderReads _, amount.2⟩

/-- The coordinator resolves the outcome to a universe and calls its installed
ledger. The delegate forwards the payload to that ledger's installed index. -/
structure ChildRegistry where
  childOf : Nat → Nat → Nat
  ledgerOf : Nat → Nat
  indexOf : Nat → Nat

/-- Physical snapshots of the exporting index at freeze and at export. -/
structure ExportObservation where
  sourceUniverse : Nat
  ledger : Nat
  index : Nat
  frozen : Nat → Physical
  frozenWords : Nat → Store
  settled : Nat → Physical
  words : Nat → Store

structure SourceExport (registry : ChildRegistry) (source : Nat) (exported : ExportObservation)
    {cutStorage : Physical} (cut : SettledExports.Cut cutStorage) (s : Physical) (store : Store) : Prop where
  sourceObserved : exported.sourceUniverse = source
  ledgerInstalled : exported.ledger = registry.ledgerOf source
  indexInstalled : exported.index = registry.indexOf exported.ledger
  freezeRead : cutStorage = exported.frozen exported.index
  freezeWordsRead : cut.store = exported.frozenWords exported.index
  exportRead : s = exported.settled exported.index
  wordsRead : store = exported.words exported.index

/-- Export the same settled position, key and strictly positive reduction
that the queue induction and the frozen-source suffix identify. -/
theorem committed_export {scope : Inv12.PendingHistory.Scope}
    {clearing : Inv12.PendingHistory.Clearing scope}
    {index : QueuedOrder.Index} {s cutStorage : Physical} {initial bids book store registry source exported}
    (committed : Committed book)
    (origin : QueuedOrder.Reachable index) (reads : QueuedOrder.Reads index s)
    (cut : SettledExports.Cut cutStorage) (suffix : Suffix clearing cutStorage initial s bids)
    (_export : SourceExport registry source exported cut s store)
    (call : ChoiceCall s)
    (observed : book call.settledSlot = exportSlot s store call.settledSlot)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2) :
    call.settledSlot = s.slot call.owner ∧
    cut.source.position call.owner = call.settledSlot ∧
    cut.source.key call.owner = call.returned.order ∧
    index.key call.settledSlot = call.returned.order ∧ 0 < call.returned.order ∧
    0 < call.returned.commitment - call.returned.remaining ∧
    reservation store call.settledSlot = call.returned.commitment - call.returned.remaining := by
  obtain ⟨strict, amount⟩ := queued_payload_reduction committed call observed queued
  obtain ⟨slot, order, assigned⟩ := QueuedOrder.export_order_readback origin reads call queued
  obtain ⟨position, key⟩ := common_cut cut suffix.common call queued strict
  exact ⟨slot, position, key, order.symm, assigned, by omega, amount⟩

structure ImportDelivery {s : Physical} (registry : ChildRegistry) (source : Nat)
    (call : ChoiceCall s) (ledger index owner : Nat)
    (payload : Inv12.ExportInventory.Account) : Prop where
  ledgerInstalled : ledger = registry.ledgerOf (registry.childOf source call.outcome)
  indexInstalled : index = registry.indexOf ledger
  ownerForwarded : owner = call.owner
  payloadForwarded : payload = call.returned

private theorem read_apply (s : Store) (writes : List Write) (address : Address)
    (frame : ∀ w ∈ writes, address ≠ w.1) : applyWrites s writes address = s address := by
  induction writes generalizing s with
  | nil => rfl
  | cons w tail ih =>
    change applyWrites (write s w) tail address = s address
    rw [ih _ (fun x hx => frame x (List.mem_cons_of_mem _ hx))]
    simp [write, frame w (by simp)]

private theorem sync_position_words (s : Store) (id amount : Nat) (updates : BucketUpdates)
    (address : Address) (separate : ∀ k, address ≠ .auxiliary k) :
    sync (assign s id key) id amount updates address = s address := by
  unfold sync
  rw [read_apply]
  · exact ite_eq_right (separate _)
  · intro w hw
    unfold syncWrites at hw
    split at hw
    · simp at hw
    · rcases List.mem_cons.mp hw with atPoint | atBucket
      · subst w
        exact separate _
      · obtain ⟨⟨bucket, value⟩, _, rfl⟩ := List.mem_map.mp atBucket
        exact separate _

-- Scalar slots use distinct symbolic addresses in the position-zero namespace.
-- Replay checks their compiler slots and packing before this interpretation.
def lastPositionWord : Address := .position 0 3
def lastNodeWord : Address := .position 0 4

def lastPositionOf (s : Store) : Nat := s lastPositionWord % 2^96
def lastNodeOf (s : Store) : Nat := s lastNodeWord

/-- The immediate allocation cut precedes tree insertion, which may allocate
a branch and increment lastNode again. -/
def incrementAllocation (s : Store) : Store :=
  applyWrites s [(lastPositionWord, s lastPositionWord - lastPositionOf s + (lastPositionOf s + 1)),
    (lastNodeWord, lastNodeOf s + 1)]

-- Node key zero is reserved for the symbolic cohort-root mapping.
def cohortRootOf (s : Store) (batch : Nat) : Nat := s (.node 0 batch)

def branchCount (root : Nat) : Nat := if root = 0 then 0 else 1

def advanceBranch (s : Store) (root : Nat) : Store :=
  if root = 0 then s else write s (lastNodeWord, lastNodeOf s + 1)

private def importWords (s : Store) (lastId lastNode owner batch : Nat) : Store :=
  applyWrites s [(.node (lastNode + 1) Layout.packed, lastId + 1),
    (.position (lastId + 1) Layout.ownerBatch, owner + batch * 2^160)]

def importLeaf (s : Store) (lastId lastNode owner price : Nat)
    (payload : Inv12.ExportInventory.Account) (root : Nat)
    (insertion : SideWrites (lastNode + 1)) : Store :=
  let leaf := PositionStorage.create (importWords s lastId lastNode owner payload.batch)
    lastId lastNode payload.rep payload.commitment price payload.remaining ⟨[], by simp⟩
  side (advanceBranch leaf root) insertion

-- Lean 4.36: the `try` below is a no-op for some `cases` alternatives; keep it for the others.
set_option linter.unusedTactic false in
private theorem importLeaf_projection (s : Store) (lastId lastNode owner price : Nat)
    (payload : Inv12.ExportInventory.Account) (root : Nat) (insertion : SideWrites (lastNode + 1)) :
    importLeaf s lastId lastNode owner price payload root insertion =
      PositionStorage.create (importWords (advanceBranch s root) lastId lastNode owner payload.batch)
        lastId lastNode payload.rep payload.commitment price payload.remaining insertion := by
  unfold importLeaf PositionStorage.create side advanceBranch lastNodeOf lastNodeWord importWords
  split
  · rfl
  · apply congrArg (fun st => applyWrites st insertion.val)
    funext a
    cases a <;> (simp [applyWrites, write, Layout.binding]; try (split <;> simp_all))

def retiredOf (s : Store) (node : Nat) : Bool :=
  retiredByte (s (.node node Layout.packed)) != 0

/-- Commitment component of Solidity accountOf, including its zero-pointer
and retired arms. _preview takes the retired bit from the selected leaf. -/
def accountCommitment (s : Store) (id : Nat) : Nat :=
  let node := nodeOf s id
  if node = 0 ∨ retiredOf s node = true then 0 else commitmentOf s node

structure ChildImport (before allocatedStore inserted final : Nat → Store) (ledger index owner id : Nat)
    (installedPosition : Nat → Nat → Nat) (childIndex : QueuedOrder.Index)
    (lastNode price : Nat) (payload : Inv12.ExportInventory.Account)
    (insertion : SideWrites (lastNode + 1)) (updates : BucketUpdates) : Prop where
  openingPosition : lastPositionOf (before index) = childIndex.lastId
  openingNode : lastNodeOf (before index) = lastNode
  positionFits : childIndex.lastId + 1 < 2^96
  nodeFits : lastNode + 1 + branchCount (cohortRootOf (before index) payload.batch) < 2^256
  allocated : id = childIndex.lastId + 1
  incremented : allocatedStore index = incrementAllocation (before index)
  ownerInstalled : installedPosition ledger owner = id
  created : inserted index = importLeaf (allocatedStore index) childIndex.lastId lastNode
    owner price payload (cohortRootOf (before index) payload.batch) insertion
  ownerFits : owner < 2^160
  batchFrame : ∀ w ∈ insertion.val, w.1 ≠ .position (childIndex.lastId + 1) Layout.ownerBatch
  packedFrame : ∀ w ∈ insertion.val, w.1 = .node (lastNode + 1) Layout.packed →
    retiredByte w.2 = 0
  insertionFrame : ReservationHistory.Frame (before index) (inserted index)
  written : Sync (assign (inserted index) id payload.order) id
    (payload.commitment - payload.remaining) updates
  committed : final index = sync (assign (inserted index) id payload.order) id
    (payload.commitment - payload.remaining) updates

theorem ChildImport.allocation_readbacks {before allocatedStore inserted final ledger index owner id
    installedPosition childIndex lastNode price payload insertion updates}
    (receipt : ChildImport before allocatedStore inserted final ledger index owner id installedPosition
      childIndex lastNode price payload insertion updates) :
    lastPositionOf (allocatedStore index) = id ∧
    lastNodeOf (allocatedStore index) = lastNode + 1 := by
  rw [receipt.incremented, receipt.allocated, ← receipt.openingPosition, ← receipt.openingNode]
  have fits := receipt.positionFits
  rw [← receipt.openingPosition] at fits
  constructor
  · change (incrementAllocation (before index) lastPositionWord) % 2^96 = _
    have word : incrementAllocation (before index) lastPositionWord =
        before index lastPositionWord - lastPositionOf (before index) +
          (lastPositionOf (before index) + 1) := by
      simp [incrementAllocation, applyWrites, write, lastPositionWord, lastNodeWord]
    rw [word]
    unfold lastPositionOf at fits ⊢
    omega
  · simp [lastNodeOf, incrementAllocation, applyWrites, write]

theorem ChildImport.final_allocation_readbacks {before allocatedStore inserted final ledger index owner id
    installedPosition childIndex lastNode price payload insertion updates}
    (receipt : ChildImport before allocatedStore inserted final ledger index owner id installedPosition
      childIndex lastNode price payload insertion updates) :
    lastPositionOf (final index) = id ∧
    lastNodeOf (final index) = lastNode + 1 + branchCount (cohortRootOf (before index) payload.batch) := by
  obtain ⟨position, node⟩ := receipt.allocation_readbacks
  have pos : final index lastPositionWord = allocatedStore index lastPositionWord := by
    rw [receipt.committed, sync_position_words _ _ _ _ _ (by simp [lastPositionWord]),
      receipt.created, importLeaf_projection]
    unfold PositionStorage.create side
    rw [read_apply]
    · by_cases empty : cohortRootOf (before index) payload.batch = 0 <;>
        simp [importWords, applyWrites, write, advanceBranch, empty, lastPositionWord, lastNodeWord,
          Layout.binding, Layout.ownerBatch]
    · intro w hw eq
      have allowed := insertion.property w hw
      simp [← eq, SideAddress, lastPositionWord, Layout.ownerBatch, Layout.claimHealth] at allowed
  have finalNode : final index lastNodeWord =
      advanceBranch (allocatedStore index) (cohortRootOf (before index) payload.batch) lastNodeWord := by
    rw [receipt.committed, sync_position_words _ _ _ _ _ (by simp [lastNodeWord]),
      receipt.created, importLeaf_projection]
    unfold PositionStorage.create side
    rw [read_apply]
    · simp [importWords, applyWrites, write, lastNodeWord, Layout.binding, Layout.ownerBatch]
    · intro w hw eq
      have allowed := insertion.property w hw
      simp [← eq, SideAddress, lastNodeWord, Layout.ownerBatch, Layout.claimHealth] at allowed
  constructor
  · simpa only [lastPositionOf, pos] using position
  · unfold lastNodeOf at node ⊢
    rw [finalNode]
    by_cases zero : cohortRootOf (before index) payload.batch = 0 <;>
      simp [advanceBranch, branchCount, zero, lastNodeOf, write, node]

theorem ChildImport.leaf_readbacks {before allocatedStore inserted final ledger index owner id installedPosition
    childIndex lastNode price payload insertion updates}
    (receipt : ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates) :
    nodeOf (final index) id = lastNode + 1 ∧
    retiredOf (final index) (nodeOf (final index) id) = false ∧
    accountCommitment (final index) id = payload.commitment ∧
    targetOf (final index) (nodeOf (final index) id) = payload.remaining := by
  have binding : nodeOf (final index) id = lastNode + 1 := by
    calc
      nodeOf (final index) id = nodeOf (inserted index) id := by
        rw [receipt.committed]
        exact sync_position_words _ _ _ _ _ (by simp)
      _ = _ := by
        rw [receipt.created, importLeaf_projection, receipt.allocated]
        exact (PositionStorage.create_reads _ _ _ _ _ _ _ _).1
  have commitment : commitmentOf (final index) (lastNode + 1) = payload.commitment := by
    calc
      commitmentOf (final index) (lastNode + 1) = commitmentOf (inserted index) (lastNode + 1) := by
        rw [receipt.committed]
        exact sync_position_words _ _ _ _ _ (by simp)
      _ = _ := by
        rw [receipt.created, importLeaf_projection]
        simp [PositionStorage.create, applyWrites, Layout.rep, Layout.commitment, Layout.price, Layout.retained]
  have target : targetOf (final index) (lastNode + 1) = payload.remaining := by
    calc
      targetOf (final index) (lastNode + 1) = targetOf (inserted index) (lastNode + 1) := by
        rw [receipt.committed]
        exact sync_position_words _ _ _ _ _ (by simp)
      _ = _ := by
        rw [receipt.created, importLeaf_projection]
        simp [PositionStorage.create, applyWrites, Layout.rep, Layout.commitment, Layout.price, Layout.retained]
  have fits : id < 2^112 := by
    rw [receipt.allocated]
    have bound := receipt.positionFits
    omega
  have initialized : retiredByte id = 0 := by
    unfold retiredByte
    rw [Nat.div_eq_of_lt fits]
  have live : retiredOf (final index) (lastNode + 1) = false := by
    have unchanged : final index (.node (lastNode + 1) Layout.packed) =
        inserted index (.node (lastNode + 1) Layout.packed) := by
      rw [receipt.committed]
      exact sync_position_words _ _ _ _ _ (by simp)
    unfold retiredOf
    rw [unchanged, receipt.created, importLeaf_projection]
    unfold PositionStorage.create side
    have packed : applyWrites (importWords (advanceBranch (allocatedStore index) (cohortRootOf (before index) payload.batch))
        childIndex.lastId lastNode owner payload.batch)
        [(.node (lastNode + 1) Layout.rep, payload.rep),
          (.node (lastNode + 1) Layout.commitment, payload.commitment),
          (.node (lastNode + 1) Layout.price, price),
          (.node (lastNode + 1) Layout.retained, payload.remaining),
          (.position (childIndex.lastId + 1) Layout.binding, lastNode + 1)]
        (.node (lastNode + 1) Layout.packed) = id := by
      simp [importWords, applyWrites, write, Layout.rep, Layout.commitment, Layout.price, Layout.retained,
        Layout.packed, ← receipt.allocated]
    rw [read_after_writes _ _ _ retiredByte (fun w hw eq => by
      rw [packed, initialized]
      exact receipt.packedFrame w hw eq), packed, initialized]
    rfl
  refine ⟨binding, ?_, ?_, ?_⟩
  · rw [binding, live]
  · simp [accountCommitment, binding, live, commitment]
  · rw [binding, target]

theorem ChildImport.batch_readback {before allocatedStore inserted final ledger index owner id installedPosition
    childIndex lastNode price payload insertion updates}
    (receipt : ChildImport before allocatedStore inserted final ledger index owner id installedPosition childIndex
      lastNode price payload insertion updates) :
    batchOf (final index) id = payload.batch := by
  unfold batchOf
  rw [receipt.committed, sync_position_words _ _ _ _ _ (by simp), receipt.created,
    importLeaf_projection, receipt.allocated]
  unfold PositionStorage.create side
  rw [read_apply _ _ _ (fun w hw => Ne.symm (receipt.batchFrame w hw))]
  have packed : (owner + payload.batch * 2^160) / 2^160 = payload.batch := by
    have := receipt.ownerFits
    omega
  simpa [importWords, applyWrites, write, Layout.rep, Layout.commitment, Layout.price, Layout.retained,
    Layout.binding, Layout.ownerBatch] using packed

/-- Compose the common-cut queue import with the delivery and the committed
readbacks at the installed child and owner position. -/
theorem committed_import {scope : Inv12.PendingHistory.Scope}
    {clearing : Inv12.PendingHistory.Clearing scope}
    {index : QueuedOrder.Index} {s cutStorage : Physical} {initial bids store}
    (committed : CommittedStore store)
    (origin : QueuedOrder.Reachable index) (reads : QueuedOrder.Reads index s)
    (cut : SettledExports.Cut cutStorage) (suffix : Suffix clearing cutStorage initial s bids)
    (call : ChoiceCall s)
    (observed : decodedSlot store call.settledSlot = exportSlot s store call.settledSlot)
    (queued : call.returned.batch = 1 ∨ call.returned.batch = 2)
    {registry source ledger childAddress owner payload exported}
    (_export : SourceExport registry source exported cut s store)
    (delivery : ImportDelivery registry source call ledger childAddress owner payload)
    {before allocatedStore inserted final installedPosition childIndex lastNode price insertion owners points id updates}
    (receipt : ChildImport before allocatedStore inserted final ledger childAddress owner id installedPosition
      childIndex lastNode price payload insertion updates)
    (history : OrderHistory.OpenHistory cut.source owners (before childAddress)
      childIndex.watermark points)
    (freshOwner : call.owner ∉ owners) (blank : order (inserted childAddress) id = 0) :
    let canonicalLedger := registry.ledgerOf (registry.childOf source call.outcome)
    let child := registry.indexOf canonicalLedger
    let installed := installedPosition canonicalLedger call.owner
    installed = childIndex.lastId + 1 ∧
    lastPositionOf (allocatedStore child) = installed ∧
    lastNodeOf (allocatedStore child) = lastNode + 1 ∧
    lastPositionOf (final child) = installed ∧
    lastNodeOf (final child) = lastNode + 1 + branchCount (cohortRootOf (before child) call.returned.batch) ∧
    nodeOf (final child) installed = lastNode + 1 ∧
    retiredOf (final child) (nodeOf (final child) installed) = false ∧
    accountCommitment (final child) installed = call.returned.commitment ∧
    targetOf (final child) (nodeOf (final child) installed) = call.returned.remaining ∧
    batchOf (final child) installed = call.returned.batch ∧
    order (final child) installed = call.returned.order ∧
    0 < order (final child) installed ∧
    reservation (final child) installed = call.returned.commitment - call.returned.remaining ∧
    OrderHistory.OpenHistory cut.source (call.owner :: owners) (final child)
      (max childIndex.watermark call.returned.order)
      (updated (assign (inserted child) installed call.returned.order) points installed
        (call.returned.commitment - call.returned.remaining)) := by
  obtain ⟨strict, _⟩ := queued_payload_reduction committed.projects call observed queued
  have child := delivery.indexInstalled.trans (congrArg registry.indexOf delivery.ledgerInstalled)
  obtain ⟨node, live, commitment, target⟩ := receipt.leaf_readbacks
  obtain ⟨allocatedId, allocatedNode⟩ := receipt.allocation_readbacks
  obtain ⟨finalId, finalNode⟩ := receipt.final_allocation_readbacks
  have batch := receipt.batch_readback
  have written := receipt.written
  rw [delivery.payloadForwarded] at written
  obtain ⟨positive, _, _, key, amount, continuation⟩ :=
    QueuedOrder.reachable_import origin reads cut suffix call queued strict childIndex
      (.frame history receipt.insertionFrame) receipt.allocated freshOwner blank written
  have syncResult := receipt.committed
  rw [delivery.payloadForwarded] at syncResult
  rw [← syncResult] at key amount continuation
  dsimp only
  rw [← child, ← delivery.ledgerInstalled, ← delivery.ownerForwarded, receipt.ownerInstalled]
  rw [delivery.payloadForwarded] at commitment target finalNode batch
  rw [← delivery.ownerForwarded] at continuation
  exact ⟨receipt.allocated, allocatedId, allocatedNode, finalId, finalNode, node, live, commitment, target, batch, key,
    key.symm ▸ positive, amount, continuation⟩

end Inv09.RetirementAccounting
