import Retained

namespace Inv09.RetirementAccounting

open PositionStorage ReadyRead ServiceFrame Service Mutation ReservationHistory ReadyExecution

/-- The guarded purchase helper reads mixed eligibility at one captured
price. Bind the retained contribution to the selected position in the
same post-request store, before any optional service. -/
theorem committed_request {s : Store} (before : Cut s)
    {id price demand target reduction : Nat}
    (pre middle insert : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (request s id target pre middle
      (requestSync s id target reduction pre middle insert updates)))
    {leaf : Leaf} {bypass : Option Tree}
    (detach : Detach (nodeOf s id) leaf before.roots.active bypass)
    (repairActive : RepairRoot bypass after.roots.active)
    (repairNext : RepairRoot (some (insertRoot before.snapshot.positionId
      {leaf with retainedCommitment := target} before.roots.next)) after.roots.next)
    (current : after.roots.current = before.roots.current)
    (strict : target < (liveAccount s id).2)
    (subtracted : Source.requestReduction
      (commitmentOf (requestEntry s id target pre middle insert)
        (nodeOf (requestEntry s id target pre middle insert) id)) target = some reduction)
    (positive : 0 < target)
    (oldFits : eligibility before.snapshot price true < Word.limit)
    (newFits : eligibility after.snapshot price true < Word.limit) :
    let final := request s id target pre middle (requestSync s id target reduction pre middle insert updates)
    let old := eligibility before.snapshot price true
    let new := eligibility after.snapshot price true
    let retained := {leaf with retainedCommitment := target}
    let removed := if price ≤ leaf.price then leaf.commitment - target else 0
    Nonempty (Catalogue.Query before.snapshot price true old) ∧
    Nonempty (Catalogue.Query after.snapshot price true new) ∧
    new + removed = old ∧
    mintCapacity new demand = mintCapacity old demand - removed ∧
    retained.id = nodeOf final id ∧ retained ∈ rootLeaves after.roots.next ∧
    targetOf final (nodeOf final id) = target ∧
    reservation final id = leaf.commitment - target ∧
    (price ≤ leaf.price → retained.eligible price true = target ∧ 0 < target) := by
  dsimp only
  obtain ⟨oldRead⟩ := eligibility_read before.snapshot price true oldFits
  obtain ⟨newRead⟩ := eligibility_read after.snapshot price true newFits
  obtain ⟨reserved, targetRead, delta⟩ :=
    request_committed (demand := demand) (multiplier := 0) before pre middle insert updates after
      detach repairActive repairNext current strict subtracted oldRead newRead
  rw [reserved] at delta
  have capacity : mintCapacity (eligibility after.snapshot price true) demand =
      mintCapacity (eligibility before.snapshot price true) demand -
        (if price ≤ leaf.price then leaf.commitment - target else 0) := by
    unfold mintCapacity
    split <;> split <;> omega
  have trees := requestTrees_of_edits before.snapshot.positionId detach repairActive repairNext
    before.activeOrdered before.nextOrdered
  have binding := (request_reads s id target pre middle
    (requestSync s id target reduction pre middle insert updates)).1
  have sameNode := detach.selected.trans binding.symm
  exact ⟨⟨oldRead⟩, ⟨newRead⟩, delta, capacity, sameNode,
    trees.insert.mem_iff.mpr (by simp), sameNode ▸ targetRead, reserved,
    fun healthy => ⟨by simp [Leaf.eligible, Leaf.weight, healthy], positive⟩⟩

/-- The selected reservation and the demand comparison belong to the same
    Ready call. The printed healthy word comes from its final index roots. -/
structure ReadyAccounting {s final : Store} (before : Cut s) (after : Cut final)
    (ledger out : Ledger) (id timestamp healthy ahead reduction released : Nat) : Prop where
  preview : Nonempty (Preview before id ledger.conservativePrice ledger.demandAttoEth healthy ahead reduction)
  positive : 0 < reduction
  incomingReservation : reservation s id = reduction
  releasedCash : out.retirementCashAttoRep = ledger.retirementCashAttoRep + released
  acceptedPrice : out.conservativePrice = ledger.conservativePrice
  liveDemand : out.demandAttoEth = ledger.demandAttoEth
  readback : ReadyReadback out final after id timestamp
  capturedDemandBacked : ledger.demandAttoEth ≤ printedHealthy out after.snapshot timestamp

theorem ReadyAccounting.returned_healthy {s final : Store} {before : Cut s} {after : Cut final}
    {ledger out : Ledger} {id timestamp healthy ahead reduction released rep commitment returned}
    (call : ReadyAccounting before after ledger out id timestamp healthy ahead reduction released)
    (getter : ledgerTotals out after.snapshot timestamp = some (rep, commitment, returned)) :
    ledger.demandAttoEth ≤ returned := by
  rw [call.readback.totals] at getter
  have values := Option.some.inj getter
  have same : printedHealthy out after.snapshot timestamp = returned :=
    congrArg (fun (triple : Nat × Nat × Nat) => triple.2.2) values
  exact same ▸ call.capturedDemandBacked

private theorem ready_accounting {s final : Store} {before : Cut s} {after : Cut final}
    {ledger out : Ledger} {id timestamp healthy ahead reduction released book}
    (committed : Committed book) (observed : book id = readSlot s id false)
    (preview : Preview before id ledger.conservativePrice ledger.demandAttoEth healthy ahead reduction)
    (credited : creditRetirement ledger released = some out)
    (readback : ReadyReadback out final after id timestamp) :
    ReadyAccounting before after ledger out id timestamp healthy ahead reduction released := by
  obtain ⟨positive, reserved⟩ := ready_input_accounting committed observed preview
  obtain ⟨price, demand, _, cash⟩ := credit_readback credited
  exact ⟨⟨preview⟩, positive, reserved, cash, price, demand, readback, demand ▸ readback.backed⟩

/-- The full branch sets the byte of the detached leaf after the reservation
sync. The word is read at that cut to preserve adjacent packed fields. -/
def fullReadyMark (s : Store) (id : Nat) (pre detach : SideWrites (nodeOf s id))
    (updates : BucketUpdates) : SideWrites (nodeOf s id) :=
  let cleared := sync (retireEntry s id pre detach) id 0 updates
  let address := Address.node (nodeOf s id) Layout.packed
  ⟨[(address, setRetiredByte (cleared address))], by dsimp [address]; simp [SideAddress]⟩

private theorem fullReadyMark_queueFree (s : Store) (id : Nat)
    (pre detach : SideWrites (nodeOf s id)) (updates : BucketUpdates) :
    QueueFree (fullReadyMark s id pre detach updates).val := by
  simp [QueueFree, fullReadyMark, reservedSlot, orderSlot, bucketSlot]

def fullReadyRetire (s : Store) (id : Nat) (pre detach : SideWrites (nodeOf s id))
    (updates : BucketUpdates) : Store :=
  fullRetire s id pre detach (fullReadyMark s id pre detach updates) updates

theorem full_ready_retired (s : Store) (id : Nat) (pre detach : SideWrites (nodeOf s id))
    (updates : BucketUpdates) :
    let final := fullReadyRetire s id pre detach updates
    retiredByte (final (.node (nodeOf final id) Layout.packed)) = 1 := by
  simp only [fullReadyRetire, fullRetire, side_binding]
  simp [fullReadyMark, side, applyWrites, write, retired_byte_set]

theorem ready_full_accounting {s : Store} (before : Cut s)
    {ledger out : Ledger} {id multiplier healthy ahead reduction timestamp : Nat}
    {book : Book} (committed : Committed book)
    (observed : book id = readSlot s id false)
    (pre detach : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (fullReadyRetire s id pre detach updates))
    (preview : Preview before id ledger.conservativePrice ledger.demandAttoEth healthy ahead reduction)
    (writers : Catalogue.Writers (trace before after id ledger.conservativePrice ledger.demandAttoEth multiplier))
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (zero : targetOf s (nodeOf s id) = 0)
    (finalRoots : after.roots = rest)
    (fresh : timestamp < ledger.priceValidUntil)
    (credited : creditRetirement ledger (repOf s (nodeOf s id)) = some out)
    {points q} (history : ReservationHistory.History s points)
    (reachable : QueuedOrder.Reachable q)
    (batch : q.batch id = batchOf s id) (key : q.key id = order s id)
    (preFree : QueueFree pre.val) (detachFree : QueueFree detach.val)
    (clear : Sync (retireEntry s id pre detach) id 0 updates)
    (bucketFits : bucket (fullReadyRetire s id pre detach updates) capacity < Word.limit)
    (repFits : rootSum after.snapshot after.snapshot.repOf < Word.limit)
    (commitmentFits : rootSum after.snapshot (storedWeight after.snapshot.words false) < Word.limit)
    (fits : eligibility after.snapshot ledger.conservativePrice false < Word.limit) :
    ReadyAccounting before after ledger out id timestamp healthy ahead reduction
      (repOf s (nodeOf s id)) ∧
    (ahead : Int) = pointPrefix points (order s id - 1) ∧
    reduction = leaf.commitment ∧
    let final := fullReadyRetire s id pre detach updates
    retiredByte (final (.node (nodeOf final id) Layout.packed)) = 1 := by
  obtain ⟨readback, prefixValue, amount⟩ := ready_full_execution before pre detach
    (fullReadyMark s id pre detach updates) updates after preview writers removed zero finalRoots
    (fullReadyMark_queueFree s id pre detach updates) fresh credited history reachable batch key
    preFree detachFree clear bucketFits repFits commitmentFits fits
  exact ⟨ready_accounting committed observed preview credited readback, prefixValue, amount,
    full_ready_retired s id pre detach updates⟩

theorem ready_partial_accounting {s : Store} (before : Cut s)
    {ledger out : Ledger} {id multiplier healthy ahead reduction newPrice timestamp : Nat}
    {book : Book} (committed : Committed book)
    (observed : book id = readSlot s id false)
    (pre middle post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (postFree : QueueFree post.val)
    (replacePre replaceMiddle replacePost : SideWrites (nodeOf (partialRetire s id pre middle post updates) id))
    (after : Cut (replace (partialRetire s id pre middle post updates) id newPrice
      replacePre replaceMiddle replacePost))
    (preview : Preview before id ledger.conservativePrice ledger.demandAttoEth healthy ahead reduction)
    {leaf rest interim detached bypass}
    (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (nonzero : leaf.retainedCommitment ≠ 0)
    (reinsert : ActiveInsertion before.snapshot.positionId (interimBoundary leaf) rest interim)
    (detach : Detach (nodeOf s id) (interimBoundary leaf) interim.active bypass)
    (repair : RepairRoot bypass detached.active)
    (current : detached.current = interim.current)
    (next : detached.next = interim.next)
    (reinsertPriced : ActiveInsertion before.snapshot.positionId
      (partialBoundary leaf newPrice) detached after.roots)
    (priced : let account := liveAccount (partialRetire s id pre middle post updates) id
      checkedBoundaryPrice account.1 account.2 multiplier = some newPrice)
    (writers : Catalogue.Writers (trace before after id ledger.conservativePrice ledger.demandAttoEth multiplier))
    (replacePreFree : QueueFree replacePre.val)
    (replaceMiddleFree : QueueFree replaceMiddle.val)
    (replacePostFree : QueueFree replacePost.val)
    (fresh : timestamp < ledger.priceValidUntil)
    (credited : creditRetirement ledger 0 = some out)
    {points q} (history : ReservationHistory.History s points)
    (reachable : QueuedOrder.Reachable q)
    (batch : q.batch id = batchOf s id) (key : q.key id = order s id)
    (preFree : QueueFree pre.val) (middleFree : QueueFree middle.val)
    (clear : Sync (retireEntry s id pre middle) id 0 updates)
    (bucketFits : bucket (replace (partialRetire s id pre middle post updates) id newPrice
        replacePre replaceMiddle replacePost) capacity < Word.limit)
    (repFits : rootSum after.snapshot after.snapshot.repOf < Word.limit)
    (commitmentFits : rootSum after.snapshot (storedWeight after.snapshot.words false) < Word.limit)
    (fits : eligibility after.snapshot ledger.conservativePrice false < Word.limit) :
    let final := replace (partialRetire s id pre middle post updates) id newPrice
      replacePre replaceMiddle replacePost
    ReadyAccounting before after ledger out id timestamp healthy ahead reduction 0 ∧
    (ahead : Int) = pointPrefix points (order s id - 1) ∧
    reduction = leaf.commitment - leaf.retainedCommitment ∧
    liveAccount final id = (repOf s (nodeOf s id), leaf.retainedCommitment) ∧
    (liveAccount final id).2 = targetOf s (nodeOf s id) ∧
    words final (nodeOf final id) Source.priceOffset = newPrice ∧
    partialBoundary leaf newPrice ∈ rootLeaves after.roots.active ∧
    (ledger.conservativePrice ≤ leaf.price →
      (partialBoundary leaf newPrice).eligible out.conservativePrice false = leaf.retainedCommitment) := by
  dsimp only
  obtain ⟨readback, prefixValue, amount, account, price, member, eligible⟩ :=
    ready_partial_execution before pre middle post updates postFree replacePre replaceMiddle replacePost
      after preview removed nonzero reinsert detach repair current next reinsertPriced priced writers
      replacePreFree replaceMiddleFree replacePostFree fresh credited history reachable batch key
      preFree middleFree clear bucketFits repFits commitmentFits fits
  have targetRead := (preview_selected preview removed).2.2.1
  exact ⟨ready_accounting committed observed preview credited readback,
    prefixValue, amount, account, (congrArg Prod.snd account).trans targetRead.symm,
    price, member, eligible⟩

end Inv09.RetirementAccounting
