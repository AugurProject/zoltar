import Getters
import Composition
import Origin

namespace Inv09.ReadyExecution

open PositionStorage ReadyRead ServiceFrame Service Mutation ReservationHistory

/-- The decoded ledger words used by the normal Ready segment. The cut
starts after the caller's checkpoint, settlement and any cure. -/
structure Ledger where
  conservativePrice : Nat
  priceValidUntil : Nat
  demandAttoEth : Nat
  retirementCashAttoRep : Nat

def creditRetirement (ledger : Ledger) (rep : Nat) : Option Ledger := do
  let cash ← Word.add ledger.retirementCashAttoRep rep
  return { ledger with retirementCashAttoRep := cash }

/-- The cash update is checked. Neither the index call nor the subsequent
boundary replacement writes price or demand in the ledger. -/
theorem credit_readback {before after : Ledger} {rep : Nat}
    (executed : creditRetirement before rep = some after) :
    after.conservativePrice = before.conservativePrice ∧
    after.demandAttoEth = before.demandAttoEth ∧
    after.priceValidUntil = before.priceValidUntil ∧
    after.retirementCashAttoRep = before.retirementCashAttoRep + rep := by
  unfold creditRetirement at executed
  cases h : Word.add before.retirementCashAttoRep rep with
  | none => simp [h] at executed
  | some cash =>
    simp [h] at executed
    subst after
    exact ⟨rfl, rfl, rfl, Word.add_value h⟩

/-- Adjacent checked prefixes provide an independent read of the selected
reservation. Positivity comes from queue allocation or reachable queued state. -/
private theorem point_executes {s points id} (history : ReservationHistory.History s points)
    (assigned : 0 < order s id) (fits : bucket s capacity < Word.limit) :
    Nonempty (PointRead s id (reservation s id)) := by
  obtain ⟨lo, hi, value, low, high, sub⟩ := range_executes history (Nat.sub_le (order s id) 1)
    (history.represented.range id) fits
  have observed : PointRead s id value := ⟨65, 65, lo, hi, assigned, low, high, sub⟩
  simpa only [observed.value_eq history] using (Nonempty.intro observed)

private theorem queued_order {s : Store} {id : Nat} {q : QueuedOrder.Index}
    (reachable : QueuedOrder.Reachable q)
    (batch : q.batch id = batchOf s id) (key : q.key id = order s id)
    (pending : batchOf s id ≠ 0) : 0 < order s id := by
  rw [← key]
  exact reachable.ordered id (batch ▸ pending)

private theorem ready_pending {s : Store} {cut : Cut s} {id price demand healthy ahead reduction}
    (preview : Preview cut id price demand healthy ahead reduction) : batchOf s id ≠ 0 := by
  intro zero
  have status := preview.ready
  simp [previewStatus, zero] at status

def printedHealthy (ledger : Ledger) (snapshot : Catalogue.Snapshot) (timestamp : Nat) : Nat :=
  if timestamp < ledger.priceValidUntil then eligibility snapshot ledger.conservativePrice false
  else 0

/-- The REP and full-commitment totals are checked before eligibility is read. -/
def sumRoots (read : Nat → Nat) (active current next : Nat) : Nat :=
  read active + read current + read next

def checkedRoots (read : Nat → Nat) (active current next : Nat) : Option Nat := do
  let first ← Word.add (read active) (read current)
  Word.add first (read next)

private theorem checkedRoots_eq {read active current next}
    (fits : sumRoots read active current next < Word.limit) :
    checkedRoots read active current next = some (sumRoots read active current next) := by
  unfold sumRoots at *
  have first : read active + read current < Word.limit := by omega
  simp [checkedRoots, Word.add, first, fits]

def totalsResult (rep commitment : Option Nat) (healthy : Nat) : Option (Nat × Nat × Nat) := do
  let r ← rep
  let c ← commitment
  return (r, c, healthy)

-- Each word fits. Either preceding sum can overflow even with zero eligible commitment.
private def overflowingRoots := checkedRoots (fun i => if i = 1 then Word.limit - 1 else 1) 1 2 3
example : totalsResult overflowingRoots (some 0) 0 = none ∧
    totalsResult (some 0) overflowingRoots 0 = none := by decide

def rootSum (s : Catalogue.Snapshot) (read : Nat → Nat) : Nat :=
  sumRoots read s.activeCursor s.currentCursor s.nextCursor

def ledgerTotals (ledger : Ledger) (s : Catalogue.Snapshot) (timestamp : Nat) :=
  let check := fun read => checkedRoots read s.activeCursor s.currentCursor s.nextCursor
  totalsResult (check s.repOf) (check (storedWeight s.words false)) (printedHealthy ledger s timestamp)

private theorem totals_read {s : Catalogue.Snapshot} (ledger : Ledger) (timestamp : Nat)
    (repFits : rootSum s s.repOf < Word.limit)
    (commitmentFits : rootSum s (storedWeight s.words false) < Word.limit) :
    ledgerTotals ledger s timestamp = some (rootSum s s.repOf,
      rootSum s (storedWeight s.words false), printedHealthy ledger s timestamp) := by
  simp only [ledgerTotals, checkedRoots_eq repFits, checkedRoots_eq commitmentFits]
  rfl

/-- Read the same captured demand at the committed ledger cut and perform
the fresh arm of totals' healthy getter on that cut's actual roots. -/
structure ReadyReadback (ledger : Ledger) (s : Store) (cut : Cut s) (id timestamp : Nat) : Prop where
  totals : ledgerTotals ledger cut.snapshot timestamp = some (rootSum cut.snapshot cut.snapshot.repOf,
    rootSum cut.snapshot (storedWeight cut.snapshot.words false), printedHealthy ledger cut.snapshot timestamp)
  healthyRead : Nonempty (Catalogue.Query cut.snapshot ledger.conservativePrice false
    (eligibility cut.snapshot ledger.conservativePrice false))
  fresh : timestamp < ledger.priceValidUntil
  backed : ledger.demandAttoEth ≤ printedHealthy ledger cut.snapshot timestamp
  cleared : reservation s id = 0
  point : Nonempty (PointRead s id 0)

/-- The selected side writes cannot alias the queue maps. A zero sync after
the clear contributes no writes, so it can be omitted from these lists. -/
def QueueFree (ws : List Write) : Prop :=
  ∀ w ∈ ws, (∀ id, reservedSlot id ≠ w.1 ∧ orderSlot id ≠ w.1) ∧
    ∀ k, bucketSlot k ≠ w.1

private theorem queue_frame (s : Store) {ws : List Write} (free : QueueFree ws) :
    Frame s (applyWrites s ws) := by
  have read (a : Address) (apart : ∀ w ∈ ws, a ≠ w.1) :
      applyWrites s ws a = s a := by
    clear free
    induction ws generalizing s with
    | nil => rfl
    | cons w tail ih =>
      change applyWrites (write s w) tail a = s a
      rw [ih _ (fun x hx => apart x (List.mem_cons_of_mem _ hx))]
      simp [write, apart w (by simp)]
  exact ⟨fun id => read _ (fun w h => ((free w h).1 id).1),
    fun id => read _ (fun w h => ((free w h).1 id).2),
    fun k => read _ (fun w h => (free w h).2 k)⟩

private theorem QueueFree.reservation {ws : List Write} (free : QueueFree ws) (id : Nat) :
    PreservesReservation id ws := fun w h => (((free w h).1 id).1).symm

private theorem frame_trans {a b c} (ab : Frame a b) (bc : Frame b c) : Frame a c :=
  ⟨fun id => (bc.points id).trans (ab.points id),
   fun id => (bc.orders id).trans (ab.orders id),
   fun k => (bc.buckets k).trans (ab.buckets k)⟩

private theorem node_frame (s : Store) (key offset value : Nat) :
    Frame s (write s (.node key offset, value)) := by
  exact ⟨fun _ => rfl, fun _ => rfl, fun _ => rfl⟩

private theorem replace_queue_frame (s : Store) (id price : Nat)
    (pre middle post : SideWrites (nodeOf s id))
    (fp : QueueFree pre.val) (fm : QueueFree middle.val) (fs : QueueFree post.val) :
    Frame s (replace s id price pre middle post) := by
  simp only [replace, liveAccount]
  exact frame_trans (frame_trans (queue_frame _ fp) (queue_frame _ fm))
    (frame_trans (node_frame _ _ _ _) (frame_trans (node_frame _ _ _ _)
      (frame_trans (node_frame _ _ _ _) (queue_frame _ fs))))

/-- The guarded purchase helper's return once the ledger and book checks pass. -/
def mintCapacity (eligible demand : Nat) : Nat :=
  if eligible > demand then eligible - demand else 0

private theorem request_capacity {old new removed demand : Nat} (delta : new + removed = old) :
    mintCapacity new demand = mintCapacity old demand - removed ∧
    ∀ cash, cash ≤ mintCapacity new demand ↔ cash ≤ mintCapacity old demand - removed := by
  have capacity : mintCapacity new demand = mintCapacity old demand - removed := by
    unfold mintCapacity
    split <;> split <;> omega
  exact ⟨capacity, fun _ => by rw [capacity]⟩

example : mintCapacity 10 3 - 4 = 3 ∧ mintCapacity 6 3 = 3 := by decide
example : mintCapacity 10 8 - 4 = 0 ∧ mintCapacity 6 8 = 0 := by decide

/-- For an ordinary positive target the selected leaf is in the next cohort
at its old price, and contributes exactly its target when healthy. -/
theorem request_execution {s : Store} (before : Cut s) {ledger : Ledger} {id target reduction multiplier : Nat}
    (pre middle insert : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (request s id target pre middle (requestSync s id target reduction pre middle insert updates)))
    {leaf : Leaf} {bypass : Option Tree}
    (detach : Detach (nodeOf s id) leaf before.roots.active bypass)
    (repairActive : RepairRoot bypass after.roots.active)
    (repairNext : RepairRoot
      (some (insertRoot before.snapshot.positionId {leaf with retainedCommitment := target}
        before.roots.next)) after.roots.next)
    (current : after.roots.current = before.roots.current)
    (strict : target < (liveAccount s id).2)
    (subtracted : Source.requestReduction
      (commitmentOf (requestEntry s id target pre middle insert)
        (nodeOf (requestEntry s id target pre middle insert) id)) target = some reduction)
    (positive : 0 < target)
    {points : Points} {q : QueuedOrder.Index}
    (room : q.watermark + 1 < capacity)
    (watermark : ∀ other, order s other ≤ q.watermark)
    (unreserved : reservation s id = 0)
    (history : ReservationHistory.History s points)
    (entryFrame : Frame (assign s id (q.watermark + 1))
      (requestEntry s id target pre middle insert))
    (checked : Sync (requestEntry s id target pre middle insert) id reduction updates)
    (bucketFits : bucket (request s id target pre middle (requestSync s id target reduction pre middle insert updates)) capacity < Word.limit)
    (oldFits : eligibility before.snapshot ledger.conservativePrice true < Word.limit)
    (newFits : eligibility after.snapshot ledger.conservativePrice true < Word.limit) :
    let final := request s id target pre middle (requestSync s id target reduction pre middle insert updates)
    let old := eligibility before.snapshot ledger.conservativePrice true
    let new := eligibility after.snapshot ledger.conservativePrice true
    Nonempty (Catalogue.Query before.snapshot ledger.conservativePrice true old) ∧
    Nonempty (Catalogue.Query after.snapshot ledger.conservativePrice true new) ∧
    Nonempty (PointRead final id (leaf.commitment - target)) ∧
    reservation final id = leaf.commitment - target ∧
    (liveAccount final id).2 = leaf.commitment ∧
    targetOf final (nodeOf final id) = target ∧
    (∃ retained ∈ rootLeaves after.roots.next,
      retained = {leaf with retainedCommitment := target} ∧
      (ledger.conservativePrice ≤ leaf.price → retained.eligible ledger.conservativePrice true = target ∧ 0 < target)) ∧
    (let removed := if ledger.conservativePrice ≤ leaf.price then leaf.commitment - target else 0
     new + removed = old ∧
     mintCapacity new ledger.demandAttoEth = mintCapacity old ledger.demandAttoEth - removed ∧
     ∀ cash, cash ≤ mintCapacity new ledger.demandAttoEth ↔
       cash ≤ mintCapacity old ledger.demandAttoEth - removed) := by
  dsimp only
  let entry := requestEntry s id target pre middle insert
  let post := requestSync s id target reduction pre middle insert updates
  let final := request s id target pre middle post
  obtain ⟨oldRead⟩ := eligibility_read before.snapshot ledger.conservativePrice true oldFits
  obtain ⟨newRead⟩ := eligibility_read after.snapshot ledger.conservativePrice true newFits
  obtain ⟨reserved, _, delta⟩ :=
    request_committed (demand := ledger.demandAttoEth) (multiplier := multiplier) before pre middle insert updates after
      detach repairActive repairNext current strict subtracted oldRead newRead
  change reservation final id = _ at reserved
  have assigned := history.assign (next_assignment watermark room unreserved)
  have installed := request_history pre middle insert (assigned.frame entryFrame) checked
  have keyPositive : 0 < order entry id := by
    rw [entryFrame.orders, assign_order, ite_eq_left rfl]
    exact Nat.succ_pos _
  have finalKey : 0 < order final id := by
    simp only [final, post, requestSync, request, side_append]
    exact (sync_order entry id reduction updates id).symm ▸ keyPositive
  have observed := point_executes installed finalKey bucketFits
  rw [reserved] at observed
  have trees := requestTrees_of_edits before.snapshot.positionId detach repairActive repairNext
    before.activeOrdered before.nextOrdered
  have member : leaf ∈ before.roots.leaves :=
    List.mem_append_left _ (List.mem_append_left _ (detach.perm.mem_iff.mpr (by simp)))
  have full : commitmentOf s (nodeOf s id) = leaf.commitment := by
    rw [← detach.selected]
    exact (selected_rep (snapshot := before.snapshot) member).weight_read false
  have binding := request_reads s id target pre middle post
  refine ⟨⟨oldRead⟩, ⟨newRead⟩, observed, reserved, ?_, ?_, ?_, ?_⟩
  · change commitmentOf final (nodeOf final id) = _
    rw [binding.1, request_keeps_commitment]
    exact full
  · rw [binding.1, binding.2.2]
  · exact ⟨_, trees.insert.mem_iff.mpr (by simp), rfl, fun healthy =>
      ⟨by simp [Leaf.eligible, Leaf.weight, healthy], positive⟩⟩
  · have removed : eligibility after.snapshot ledger.conservativePrice true +
        (if ledger.conservativePrice ≤ leaf.price then leaf.commitment - target else 0) =
        eligibility before.snapshot ledger.conservativePrice true := reserved ▸ delta
    exact ⟨removed, request_capacity removed⟩

private theorem ready_point {s final : Store} {points id updates}
    (history : ReservationHistory.History s points)
    (clear : Sync s id 0 updates) (suffix : Frame (sync s id 0 updates) final)
    (assigned : 0 < order s id)
    (bucketFits : bucket final capacity < Word.limit) :
    Nonempty (PointRead final id 0) := by
  have finalKey : 0 < order final id := by rwa [suffix.orders, sync_order]
  have observed := point_executes ((history.sync clear).frame suffix) finalKey bucketFits
  simpa only [suffix.points, sync, sync_readback] using observed

/-- Full Ready removes the selected leaf. The fresh totals getter still
backs the exact demand word passed to retire, after the checked cash credit. -/
theorem ready_full_execution {s : Store} (before : Cut s)
    {ledger out : Ledger} {id multiplier healthy ahead reduction timestamp : Nat}
    (pre detach post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (fullRetire s id pre detach post updates))
    (preview : Preview before id ledger.conservativePrice ledger.demandAttoEth healthy ahead reduction)
    (writers : Catalogue.Writers (trace before after id ledger.conservativePrice ledger.demandAttoEth multiplier))
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (zero : targetOf s (nodeOf s id) = 0)
    (finalRoots : after.roots = rest)
    (postFree : QueueFree post.val)
    (fresh : timestamp < ledger.priceValidUntil)
    (credited : creditRetirement ledger (repOf s (nodeOf s id)) = some out)
    {points q} (history : ReservationHistory.History s points)
    (reachable : QueuedOrder.Reachable q)
    (batch : q.batch id = batchOf s id) (key : q.key id = order s id)
    (preFree : QueueFree pre.val) (detachFree : QueueFree detach.val)
    (clear : Sync (retireEntry s id pre detach) id 0 updates)
    (bucketFits : bucket (fullRetire s id pre detach post updates) capacity < Word.limit)
    (repFits : rootSum after.snapshot after.snapshot.repOf < Word.limit)
    (commitmentFits : rootSum after.snapshot (storedWeight after.snapshot.words false) < Word.limit)
    (fits : eligibility after.snapshot ledger.conservativePrice false < Word.limit) :
    ReadyReadback out _ after id timestamp ∧
    (ahead : Int) = pointPrefix points (order s id - 1) ∧
    reduction = leaf.commitment := by
  obtain ⟨read⟩ := eligibility_read after.snapshot ledger.conservativePrice false fits
  obtain ⟨backs, _, _, cleared⟩ :=
    ready_full_committed before pre detach post updates after preview writers
      removed zero finalRoots (postFree.reservation id) read
  have detachFrame : Frame s (retireEntry s id pre detach) :=
    frame_trans (queue_frame _ preFree) (queue_frame _ detachFree)
  have suffix : Frame (sync (retireEntry s id pre detach) id 0 updates)
      (fullRetire s id pre detach post updates) := by
    simp only [fullRetire, retireClear, side_append]
    exact queue_frame _ postFree
  have assigned := queued_order reachable batch key (ready_pending preview)
  have point := ready_point (history.frame detachFrame) clear suffix
    (by rwa [detachFrame.orders]) bucketFits
  obtain ⟨price, demand, validity, _⟩ := credit_readback credited
  have finalFresh : timestamp < out.priceValidUntil := validity ▸ fresh
  obtain ⟨_, _, target, _, reductionValue, _, _⟩ := preview_selected preview removed
  refine ⟨⟨totals_read out timestamp repFits commitmentFits, ?_, finalFresh, ?_, cleared, point⟩, ahead_read history preview.readAhead, ?_⟩
  · rw [price]
    exact ⟨read⟩
  · simpa [printedHealthy, finalFresh, price, demand] using backs
  · simpa [← target, zero] using reductionValue

private theorem writer_key {s f : Store} {before : Cut s} {after : Cut f}
    {id price demand multiplier} {leaf : Leaf}
    (writers : Catalogue.Writers (trace before after id price demand multiplier))
    (member : leaf ∈ before.roots.leaves) :
    WriterKey multiplier (repOf s leaf.id) leaf.commitment leaf.price := by
  have represented := selected_rep (snapshot := before.snapshot) member
  have live := writers.live leaf member
  change (writers.book (before.snapshot.positionId leaf.id)).bind WriterHistory.Entry.liveWords =
    some ⟨repOf s leaf.id, storedWeight before.snapshot.words false leaf.id,
      before.snapshot.words leaf.id Source.priceOffset⟩ at live
  rw [represented.weight_read false, represented.min_read] at live
  cases h : writers.book (before.snapshot.positionId leaf.id) with
  | none => simp [h] at live
  | some entry =>
    let indexed := {leaf with id := before.snapshot.positionId leaf.id}
    exact writers.history.incomingKey (leaf := indexed) h (by simpa [h] using! live)

/-- Partial Ready keeps REP on the served ID, installs the target as
active commitment and rekeys it before the backing getter is evaluated. -/
theorem ready_partial_execution {s : Store} (before : Cut s)
    {ledger out : Ledger} {id multiplier healthy ahead reduction newPrice timestamp : Nat}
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
    ReadyReadback out final after id timestamp ∧
    (ahead : Int) = pointPrefix points (order s id - 1) ∧
    reduction = leaf.commitment - leaf.retainedCommitment ∧
    liveAccount final id = (repOf s (nodeOf s id), leaf.retainedCommitment) ∧
    words final (nodeOf final id) Source.priceOffset = newPrice ∧
    partialBoundary leaf newPrice ∈ rootLeaves after.roots.active ∧
    (ledger.conservativePrice ≤ leaf.price →
      (partialBoundary leaf newPrice).eligible out.conservativePrice false = leaf.retainedCommitment) := by
  dsimp only
  obtain ⟨read⟩ := eligibility_read after.snapshot ledger.conservativePrice false fits
  obtain ⟨backs, _, _, cleared, _, _⟩ :=
    ready_partial_committed before pre middle post updates (postFree.reservation id)
      replacePre replaceMiddle replacePost after preview removed nonzero reinsert detach repair current next
      reinsertPriced priced writers (replacePreFree.reservation id) (replaceMiddleFree.reservation id)
      (replacePostFree.reservation id) read
  have detachFrame : Frame s (retireEntry s id pre middle) :=
    frame_trans (queue_frame _ preFree) (queue_frame _ middleFree)
  have interimFrame : Frame (sync (retireEntry s id pre middle) id 0 updates)
      (partialRetire s id pre middle post updates) := by
    simp only [partialRetire, retire, retireClear, side_append]
    exact frame_trans (node_frame _ _ _ _) (frame_trans (node_frame _ _ _ _) (queue_frame _ postFree))
  have suffix := frame_trans interimFrame (replace_queue_frame _ id newPrice
    replacePre replaceMiddle replacePost replacePreFree replaceMiddleFree replacePostFree)
  have assigned := queued_order reachable batch key (ready_pending preview)
  have point := ready_point (history.frame detachFrame) clear suffix
    (by rwa [detachFrame.orders]) bucketFits
  obtain ⟨price, demand, validity, _⟩ := credit_readback credited
  have finalFresh : timestamp < out.priceValidUntil := validity ▸ fresh
  obtain ⟨sub, _, target, _, reductionValue, _, _⟩ := preview_selected preview removed
  obtain ⟨_, interimAccount, _⟩ :=
    retire_reads s id pre (retireClear s id pre middle updates) post
  obtain ⟨binding, finalAccount⟩ :=
    replace_reads (partialRetire s id pre middle post updates) id newPrice
      replacePre replaceMiddle replacePost
  have member : partialBoundary leaf newPrice ∈ rootLeaves after.roots.active := by
    rw [← reinsertPriced.2.2.leaves]
    exact (insertRoot_perm _ _ _).mem_iff.mpr (by simp)
  have represented := selected_rep (snapshot := after.snapshot)
    (List.mem_append_left _ (List.mem_append_left _ member))
  refine ⟨⟨totals_read out timestamp repFits commitmentFits, ?_, finalFresh, ?_, cleared, point⟩, ahead_read history preview.readAhead, reductionValue, ?_, ?_, member, ?_⟩
  · rw [price]
    exact ⟨read⟩
  · simpa [printedHealthy, finalFresh, price, demand] using backs
  · rw [finalAccount, partialRetire, interimAccount, target]
  · have finalBinding := binding.trans (retire_reads s id pre (retireClear s id pre middle updates) post).1
    rw [finalBinding, ← removed.frame.1]
    exact represented.min_read
  · intro healthyBefore
    obtain ⟨selected, listed⟩ := removed.frame
    rw [promote_leaves] at listed
    have oldMember : leaf ∈ before.roots.leaves := listed.mem_iff.mpr (by simp)
    have checkedPrice : checkedBoundaryPrice (repOf s leaf.id) leaf.retainedCommitment
        multiplier = some newPrice := by
      change checkedBoundaryPrice (liveAccount (retire s id pre (retireClear s id pre middle updates) post) id).1
        (liveAccount (retire s id pre (retireClear s id pre middle updates) post) id).2 multiplier = some newPrice at priced
      rw [interimAccount, target, ← selected] at priced
      exact priced
    have stillHealthy := final_boundary_healthy (writer_key writers oldMember)
      (Word.sub_value sub).1 checkedPrice healthyBefore nonzero
    simp [price, Leaf.eligible, Leaf.weight, partialBoundary, stillHealthy]

end Inv09.ReadyExecution
