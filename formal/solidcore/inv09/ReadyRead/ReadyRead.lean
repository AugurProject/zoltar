import ReadHistory

namespace Inv09.ReadyRead

open PositionStorage ServiceFrame Service Mutation

def rootEntry (cursor : Nat) (tree : Option Tree) : List PositionOrder.Root :=
  tree.toList.map (fun t => (cursor, t))

/-- The selected root slots and the local execution projections at a committed
cut. The economic and ID histories must restore the same frontier. -/
structure Cut (s : Store) where
  roots : Roots
  rootOf : Nat → Nat
  currentBatch : Nat
  nextBatch : Nat
  importsOpen : Bool
  emptyActive : roots.active = none → rootOf 0 = 0
  emptyCurrent : roots.current = none → (if currentBatch = 0 then 0 else rootOf currentBatch) = 0
  emptyNext : roots.next = none → rootOf nextBatch = 0
  economic : History (words s)
    (rootEntry (rootOf 0) roots.active ++
     rootEntry (if currentBatch = 0 then 0 else rootOf currentBatch) roots.current ++
     rootEntry (rootOf nextBatch) roots.next)
  identity : PositionOrder.History (orderStorage s rootOf)
    (rootEntry (rootOf 0) roots.active ++
     rootEntry (if currentBatch = 0 then 0 else rootOf currentBatch) roots.current ++
     rootEntry (rootOf nextBatch) roots.next)
  activeOrdered : rootOrdered roots.active
  currentOrdered : rootOrdered roots.current
  nextOrdered : rootOrdered roots.next
  uniqueNode : ∀ a b, nodeOf s a ≠ 0 → nodeOf s a = nodeOf s b → a = b

def batchOf (s : Store) (id : Nat) : Nat := s (.position id Layout.ownerBatch) / 2^160

-- Disjoint symbolic addresses for the three mappings checked by the layout audit.
def reservedSlot (id : Nat) : Address := .auxiliary (3 * id)
def orderSlot (id : Nat) : Address := .auxiliary (3 * id + 1)
def bucketSlot (key : Nat) : Address := .auxiliary (3 * key + 2)

def reservation (s : Store) (id : Nat) : Nat := s (reservedSlot id)

private theorem atRoot {w n r} (empty : r = none → n = 0)
    (h : Certified w (rootEntry n r)) : RepresentsRoot w n r := by
  cases r with
  | none => exact empty rfl
  | some t => exact h (n, t) (by simp [rootEntry])

private theorem boundAtRoot {st n r x}
    (valid : PositionOrder.Valid st (rootEntry n r)) (mem : x ∈ rootLeaves r) :
    st.positionId x.id ≠ 0 ∧ st.nodeOf (st.positionId x.id) = x.id := by
  cases r with
  | none => simp [rootLeaves] at mem
  | some t => exact cache_member (valid (n, t) (by simp [rootEntry])) mem

def Cut.snapshot {s : Store} (cut : Cut s) : Catalogue.Snapshot where
  roots := cut.roots
  words := words s
  activeCursor := cut.rootOf 0
  currentCursor := if cut.currentBatch = 0 then 0 else cut.rootOf cut.currentBatch
  nextCursor := cut.rootOf cut.nextBatch
  nodeOf := nodeOf s
  positionId := (orderStorage s cut.rootOf).positionId
  batchOf := batchOf s
  reservedReduction := fun id => reservation s id
  importsOpen := cut.importsOpen
  active := atRoot cut.emptyActive (fun r h => cut.economic.certified r
    (List.mem_append_left _ (List.mem_append_left _ h)))
  current := atRoot cut.emptyCurrent (fun r h => cut.economic.certified r
    (List.mem_append_left _ (List.mem_append_right _ h)))
  next := atRoot cut.emptyNext (fun r h => cut.economic.certified r (List.mem_append_right _ h))
  activeOrdered := cut.activeOrdered
  currentOrdered := cut.currentOrdered
  nextOrdered := cut.nextOrdered
  positionBound := by
    intro x h
    rcases (List.mem_append.mp h) with h | h
    · rcases (List.mem_append.mp h) with h | h
      · exact boundAtRoot (fun r m => cut.identity.valid r
          (List.mem_append_left _ (List.mem_append_left _ m))) h
      · exact boundAtRoot (fun r m => cut.identity.valid r
          (List.mem_append_left _ (List.mem_append_right _ m))) h
    · exact boundAtRoot (fun r m => cut.identity.valid r (List.mem_append_right _ m)) h
  uniqueNode := cut.uniqueNode

def trace {s f : Store} (before : Cut s) (after : Cut f)
    (id accepted demand multiplier : Nat) : Catalogue.Trace :=
  ⟨before.snapshot, after.snapshot, id, accepted, demand, multiplier⟩

theorem query_read {snapshot price retained value}
    (q : Catalogue.Query snapshot price retained value) :
    value = eligibleSum price false (rootLeaves snapshot.roots.active) +
      eligibleSum price retained (rootLeaves snapshot.roots.current) +
      eligibleSum price retained (rootLeaves snapshot.roots.next) := by
  rw [checked_cohort_total q.firstTwo q.all, root_query_value snapshot.active q.active,
    root_query_value snapshot.current q.current, root_query_value snapshot.next q.next,
    rootEligible_eq_sum _ _ snapshot.activeOrdered,
    rootEligible_eq_sum _ _ snapshot.currentOrdered,
    rootEligible_eq_sum _ _ snapshot.nextOrdered]

/-- Observed successful loop updates, indexed by Fenwick bucket key. -/
abbrev BucketUpdates := List (Nat × Nat)

def syncWrites (entry : Store) (id amount : Nat) (updates : BucketUpdates) : List Write :=
  if reservation entry id = amount then []
  else (reservedSlot id, amount) :: updates.map (fun (key, value) => (bucketSlot key, value))

def PreservesReservation (id : Nat) (ws : List Write) : Prop :=
  ∀ w ∈ ws, w.1 ≠ reservedSlot id

theorem reservation_after_writes (entry : Store) (id : Nat) (ws : List Write)
    (apart : PreservesReservation id ws) :
    reservation (applyWrites entry ws) id = reservation entry id := by
  induction ws generalizing entry with
  | nil => rfl
  | cons w ws ih =>
    change reservation (applyWrites (write entry w) ws) id = _
    rw [ih _ (fun x hx => apart x (List.mem_cons_of_mem _ hx))]
    simp [reservation, write, Ne.symm (apart w (by simp))]

theorem side_reservation (entry : Store) (id : Nat) (ws : SideWrites key)
    (apart : PreservesReservation id ws.val) :
    reservation (side entry ws) id = reservation entry id :=
  reservation_after_writes entry id ws.val apart

theorem sync_readback (entry : Store) (id amount : Nat) (updates : BucketUpdates) :
    reservation (applyWrites entry (syncWrites entry id amount updates)) id = amount := by
  unfold syncWrites
  split
  · assumption
  · change reservation (applyWrites (write entry (reservedSlot id, amount)) _) id = amount
    rw [reservation_after_writes]
    · simp [reservation, write]
    · intro w hw
      obtain ⟨⟨key, value⟩, _, rfl⟩ := List.mem_map.mp hw
      simp only [bucketSlot, reservedSlot, ne_eq, Address.auxiliary.injEq]
      omega

def appendSide (first second : SideWrites key) : SideWrites key :=
  ⟨first.val ++ second.val, fun w hw =>
    (List.mem_append.mp hw).elim (first.property w) (second.property w)⟩

theorem side_append (entry : Store) (first second : SideWrites key) :
    side entry (appendSide first second) = side (side entry first) second :=
  List.foldl_append

def syncSide (entry : Store) (id amount : Nat) (updates : BucketUpdates) (key : Nat) :
    SideWrites key :=
  ⟨syncWrites entry id amount updates, by
    intro w hw
    unfold syncWrites at hw
    split at hw
    · simp at hw
    · rcases List.mem_cons.mp hw with rfl | hw
      · trivial
      · obtain ⟨⟨bucket, value⟩, _, rfl⟩ := List.mem_map.mp hw
        trivial⟩

-- The request call follows insertion, with no later caller writes in this projection.
def requestEntry (s : Store) (id target : Nat)
    (pre middle insert : SideWrites (nodeOf s id)) : Store :=
  request s id target pre middle insert

def requestSync (s : Store) (id target reduction : Nat)
    (pre middle insert : SideWrites (nodeOf s id)) (updates : BucketUpdates) :
    SideWrites (nodeOf s id) :=
  appendSide insert (syncSide (requestEntry s id target pre middle insert) id reduction updates _)

theorem request_reservation (s : Store) (id target reduction : Nat)
    (pre middle insert : SideWrites (nodeOf s id)) (updates : BucketUpdates) :
    reservation (request s id target pre middle (requestSync s id target reduction pre middle insert updates))
      id = reduction := by
  simp only [requestSync, request, side_append]
  exact sync_readback (requestEntry s id target pre middle insert) id reduction updates

-- Both Ready branches clear after detach, before either branch changes the leaf.
def retireEntry (s : Store) (id : Nat) (pre detach : SideWrites (nodeOf s id)) : Store :=
  side (side s pre) detach

def retireClear (s : Store) (id : Nat) (pre detach : SideWrites (nodeOf s id))
    (updates : BucketUpdates) : SideWrites (nodeOf s id) :=
  appendSide detach (syncSide (retireEntry s id pre detach) id 0 updates _)

def fullRetire (s : Store) (id : Nat) (pre detach post : SideWrites (nodeOf s id))
    (updates : BucketUpdates) : Store :=
  side (side (side s pre) (retireClear s id pre detach updates)) post

theorem full_reservation (s : Store) (id : Nat)
    (pre detach post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (postFrame : PreservesReservation id post.val) :
    reservation (fullRetire s id pre detach post updates) id = 0 := by
  unfold fullRetire
  rw [side_reservation _ _ _ postFrame, retireClear, side_append]
  exact sync_readback (retireEntry s id pre detach) id 0 updates

def partialRetire (s : Store) (id : Nat) (pre detach post : SideWrites (nodeOf s id))
    (updates : BucketUpdates) : Store :=
  retire s id pre (retireClear s id pre detach updates) post

theorem partial_reservation (s : Store) (id : Nat)
    (pre detach post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (postFrame : PreservesReservation id post.val) :
    reservation (partialRetire s id pre detach post updates) id = 0 := by
  simp only [partialRetire, retire, retireClear, side_append]
  rw [side_reservation _ _ _ postFrame]
  change reservation (write (write _ _) _) id = 0
  simpa only [reservation, write, reservedSlot, reduceCtorEq, ite_false] using!
    sync_readback (retireEntry s id pre detach) id 0 updates

theorem replace_reservation (s : Store) (id price : Nat)
    (pre middle post : SideWrites (nodeOf s id))
    (preFrame : PreservesReservation id pre.val)
    (middleFrame : PreservesReservation id middle.val)
    (postFrame : PreservesReservation id post.val) :
    reservation (replace s id price pre middle post) id = reservation s id := by
  simp only [replace, liveAccount]
  rw [side_reservation _ _ _ postFrame]
  change reservation (write (write (write _ _) _) _) id = _
  simp only [reservation, write, reservedSlot, reduceCtorEq, ite_false]
  exact (side_reservation _ _ _ middleFrame).trans
    (side_reservation _ _ _ preFrame)

/-- Checked reads of the actual visited Fenwick buckets, in source order. -/
def readPrefix (bucket : Nat → Nat) : Nat → Nat → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, cursor, acc =>
    if cursor = 0 then some acc else do
      let acc ← Word.add acc (bucket cursor)
      readPrefix bucket fuel (cursor &&& (cursor - 1)) acc

def queuedAhead (order : Nat) (bucket : Nat → Nat) (fuel : Nat) : Option Nat :=
  if order = 0 then some 0 else readPrefix bucket fuel (order - 1) 0

def spare (healthy demand : Nat) : Nat := if healthy > demand then healthy - demand else 0

theorem spare_value (healthy demand : Nat) : spare healthy demand = healthy - demand := by
  unfold spare
  split <;> omega

/-- Raw success observations from preview, with account fields read through
the position binding. Live is the observed nonretired arm of accountOf. -/
structure Preview {s : Store} (cut : Cut s) (id accepted demand healthy ahead reduction : Nat) where
  fuel : Nat
  query : Catalogue.Query cut.snapshot accepted false healthy
  readAhead : queuedAhead (s (orderSlot id)) (fun k => s (bucketSlot k))
    fuel = some ahead
  subtracted : Word.sub (liveAccount s id).2 (targetOf s (nodeOf s id)) = some reduction
  ready : previewStatus cut.importsOpen (batchOf s id) (liveAccount s id).2 healthy demand
    ahead (words s (nodeOf s id) Source.priceOffset) accepted reduction = .ready

theorem selected_rep {snapshot : Catalogue.Snapshot} {leaf : Leaf}
    (mem : leaf ∈ snapshot.roots.leaves) : Represents snapshot.words leaf.id (.leaf leaf) := by
  have inRoot {w c r} (rep : RepresentsRoot w c r) (mem : leaf ∈ rootLeaves r) :
      Represents w leaf.id (.leaf leaf) := by
    cases r with
    | none => simp [rootLeaves] at mem
    | some t => exact member_represents rep mem
  rcases List.mem_append.mp mem with h | h
  · rcases List.mem_append.mp h with h | h
    · exact inRoot snapshot.active h
    · exact inRoot snapshot.current h
  · exact inRoot snapshot.next h

theorem preview_selected {s : Store} {cut : Cut s} {id accepted demand healthy ahead reduction}
    (p : Preview cut id accepted demand healthy ahead reduction)
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote cut.roots) rest) :
    Word.sub leaf.commitment leaf.retainedCommitment = some reduction ∧
    previewStatus cut.importsOpen (batchOf s id) leaf.commitment healthy demand ahead
      leaf.price accepted reduction = .ready ∧
    targetOf s (nodeOf s id) = leaf.retainedCommitment ∧
    healthy = eligibleSum accepted false (leaf :: rest.leaves) ∧
    reduction = leaf.commitment - leaf.retainedCommitment ∧
    demand + ahead + (if accepted ≤ leaf.price then reduction else 0) ≤ healthy ∧
    ahead + (if accepted ≤ leaf.price then reduction else 0) ≤ spare healthy demand := by
  obtain ⟨key, listed⟩ := removed.frame
  rw [promote_leaves] at listed
  have read := selected_rep (snapshot := cut.snapshot) (leaf := leaf) (listed.mem_iff.mpr (by simp))
  have full : (liveAccount s id).2 = leaf.commitment := by
    change storedWeight (words s) false (nodeOf s id) = _
    rw [← key]
    exact read.weight_read false
  have retained : targetOf s (nodeOf s id) = leaf.retainedCommitment := by
    change storedWeight (words s) true (nodeOf s id) = _
    rw [← key]
    exact read.weight_read true
  have price : words s (nodeOf s id) Source.priceOffset = leaf.price := key ▸ read.min_read
  have subtracted := p.subtracted
  have ready := p.ready
  rw [full, retained] at subtracted
  rw [full, price] at ready
  obtain ⟨d, a, r⟩ := ready_guards ready
  unfold Source.demandBlocked at d
  unfold Source.earlierBlocked at a
  unfold Source.reductionBlocked at r
  have fits : demand + ahead + (if accepted ≤ leaf.price then reduction else 0) ≤ healthy := by
    split
    · omega
    · omega
  refine ⟨subtracted, ready, retained, ?_, (Word.sub_value subtracted).2, fits, ?_⟩
  · rw [query_read p.query, ← eligibleSum_append, ← eligibleSum_append]
    exact eligibleSum_perm listed accepted false
  · rw [spare_value]
    omega


theorem request_keeps_commitment (s : Store) (id target : Nat)
    (pre middle post : SideWrites (nodeOf s id)) :
    commitmentOf (request s id target pre middle post) (nodeOf s id) =
      commitmentOf s (nodeOf s id) := by
  simp only [request, side_binding, side_commitment]
  have untouched (entry : Store) :
      commitmentOf (write entry (.node (nodeOf s id) Layout.retained, target)) (nodeOf s id) =
        commitmentOf entry (nodeOf s id) := by
    simp [commitmentOf, write, Layout.commitment, Layout.retained]
  rw [untouched, side_commitment, side_commitment]

theorem request_committed {s : Store} (before : Cut s) {id price demand multiplier target : Nat}
    (pre middle insert : SideWrites (nodeOf s id))
    (updates : BucketUpdates) {reduction : Nat}
    (after : Cut (request s id target pre middle (requestSync s id target reduction pre middle insert updates)))
    {leaf : Leaf} {bypass : Option Tree} {old new : Nat}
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
    (oldRead : Catalogue.Query before.snapshot price true old)
    (newRead : Catalogue.Query after.snapshot price true new) :
    after.snapshot.reservedReduction id = leaf.commitment - target ∧
    targetOf (request s id target pre middle (requestSync s id target reduction pre middle insert updates)) leaf.id = target ∧
    new + (if price ≤ leaf.price then after.snapshot.reservedReduction id else 0) = old := by
  let post := requestSync s id target reduction pre middle insert updates
  let t := trace before after id price demand multiplier
  have membership : leaf ∈ before.roots.leaves :=
    List.mem_append_left _ (List.mem_append_left _ (detach.perm.mem_iff.mpr (by simp)))
  have read := selected_rep (snapshot := before.snapshot) membership
  have full : (liveAccount s id).2 = leaf.commitment := by
    change storedWeight (words s) false (nodeOf s id) = _
    rw [← detach.selected]
    exact read.weight_read false
  rw [full] at strict
  have reductionRead := subtracted
  have binding := (request_reads s id target pre middle insert).1
  change nodeOf (requestEntry s id target pre middle insert) id = nodeOf s id at binding
  rw [binding, requestEntry, request_keeps_commitment] at reductionRead
  change Word.sub (liveAccount s id).2 target = some reduction at reductionRead
  rw [full] at reductionRead
  have reserved : Source.requestReduction leaf.commitment target =
      some (t.after.reservedReduction id) := by
    change Word.sub leaf.commitment target = some (reservation (request s id target pre middle post) id)
    exact reductionRead.trans (congrArg some (request_reservation s id target reduction pre middle insert updates).symm)
  have frame := PositionStorage.request_catalogue (t := t) pre middle post
    detach.selected.symm ⟨rfl, rfl⟩ ⟨rfl, rfl⟩
  have h := Catalogue.request_removes_only_reduction
    (⟨frame, bypass, detach, repairActive, repairNext, current, strict, reserved⟩ :
      Catalogue.Request t leaf target) oldRead newRead
  exact ⟨h.2.2.2.2.1, detach.selected.symm ▸ (request_reads s id target pre middle post).2.2,
    h.2.2.2.2.2.2⟩

private theorem ready_committed {s f : Store} (before : Cut s) (after : Cut f)
    {id price demand multiplier healthy ahead reduction boundary actual : Nat}
    (preview : Preview before id price demand healthy ahead reduction)
    (writers : Catalogue.Writers (trace before after id price demand multiplier))
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (suffix : ReadySuffix before.snapshot.positionId (nodeOf s id) leaf
      (repOf s leaf.id) multiplier rest after.roots boundary)
    (live : leaf.retainedCommitment ≠ 0 →
      Catalogue.LiveFrame (trace before after id price demand multiplier) leaf.id)
    (clear : reservation f id = 0)
    (readAfter : Catalogue.Query after.snapshot price false actual) :
    demand ≤ actual ∧
    healthy = eligibleSum price false (leaf :: rest.leaves) ∧
    ahead + (if price ≤ leaf.price then leaf.commitment - leaf.retainedCommitment else 0)
      ≤ spare healthy demand ∧
    after.snapshot.reservedReduction id = 0 ∧
    FinalTree leaf (repOf s leaf.id) multiplier rest.leaves after.roots.leaves ∧
    (boundary = 0 ∧ leaf.retainedCommitment = 0 ∨
      boundary = id ∧ leaf.retainedCommitment ≠ 0) := by
  obtain ⟨sub, status, _, total, reductionValue, _, fits⟩ := preview_selected preview removed
  let t := trace before after id price demand multiplier
  have result := Catalogue.ready_completion_preserves_backing writers
    (⟨live, rest, removed, suffix, ahead, reduction, sub, status⟩ :
      Catalogue.Ready t leaf healthy boundary) preview.query
  have value := query_read readAfter
  rw [← eligibleSum_append, ← eligibleSum_append] at value
  rw [reductionValue] at fits
  exact ⟨value ▸ result.1, total, fits, clear, result.2.2.1, result.2.2.2.2⟩

/-- The zero-target branch leaves exactly the roots after queued removal. -/
theorem ready_full_committed {s : Store} (before : Cut s)
    {id price demand multiplier healthy ahead reduction actual : Nat}
    (pre detach post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (after : Cut (fullRetire s id pre detach post updates))
    (preview : Preview before id price demand healthy ahead reduction)
    (writers : Catalogue.Writers (trace before after id price demand multiplier))
    {leaf rest} (removed : QueuedRemoval (nodeOf s id) leaf (promote before.roots) rest)
    (zero : targetOf s (nodeOf s id) = 0)
    (finalRoots : after.roots = rest)
    (postFrame : PreservesReservation id post.val)
    (readAfter : Catalogue.Query after.snapshot price false actual) :
    demand ≤ actual ∧
    healthy = eligibleSum price false (leaf :: rest.leaves) ∧
    ahead + (if price ≤ leaf.price then leaf.commitment else 0) ≤ spare healthy demand ∧
    after.snapshot.reservedReduction id = 0 := by
  have full := (preview_selected preview removed).2.2.1.symm.trans zero
  have suffix : ReadySuffix before.snapshot.positionId (nodeOf s id) leaf
      (repOf s leaf.id) multiplier rest after.roots 0 := finalRoots ▸ .full full
  obtain ⟨backs, total, fits, cleared, _, _⟩ :=
    ready_committed before after preview writers removed suffix
      (fun survives => (survives full).elim) (full_reservation s id pre detach post updates postFrame) readAfter
  exact ⟨backs, total, by simpa [full] using fits, cleared⟩

/-- The suffix certificate for partial service uses the actual interim
account operands of the ledger replacement. -/
theorem ready_partial_committed {s : Store} (before : Cut s)
    {id accepted demand multiplier healthy ahead reduction newPrice : Nat}
    (pre middle post : SideWrites (nodeOf s id)) (updates : BucketUpdates)
    (postFrame : PreservesReservation id post.val)
    (replacePre replaceMiddle replacePost : SideWrites (nodeOf (partialRetire s id pre middle post updates) id))
    (after : Cut (replace (partialRetire s id pre middle post updates) id newPrice
      replacePre replaceMiddle replacePost))
    (preview : Preview before id accepted demand healthy ahead reduction)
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
    (writers : Catalogue.Writers (trace before after id accepted demand multiplier))
    (replacePreFrame : PreservesReservation id replacePre.val)
    (replaceMiddleFrame : PreservesReservation id replaceMiddle.val)
    (replacePostFrame : PreservesReservation id replacePost.val)
    {actual : Nat} (readAfter : Catalogue.Query after.snapshot accepted false actual) :
    demand ≤ actual ∧
    healthy = eligibleSum accepted false (leaf :: rest.leaves) ∧
    ahead + (if accepted ≤ leaf.price then leaf.commitment - leaf.retainedCommitment else 0)
      ≤ spare healthy demand ∧
    after.snapshot.reservedReduction id = 0 ∧
    FinalTree leaf (repOf s leaf.id) multiplier rest.leaves after.roots.leaves ∧
    before.snapshot.positionId (nodeOf s id) = id := by
  let t := trace before after id accepted demand multiplier
  have storage := service_catalogue (t := t) pre (retireClear s id pre middle updates) post replacePre replaceMiddle replacePost
    removed.frame.1.symm ⟨rfl, rfl⟩ ⟨rfl, rfl⟩ priced
  have retainedAtLeaf : targetOf s leaf.id = leaf.retainedCommitment :=
    removed.frame.1.symm ▸ (preview_selected preview removed).2.2.1
  have suffix : ReadySuffix before.snapshot.positionId (nodeOf s id) leaf
      (repOf s leaf.id) multiplier rest after.roots (before.snapshot.positionId (nodeOf s id)) := by
    refine .retained nonzero reinsert detach repair current next ?_ reinsertPriced
    simpa only [retainedAtLeaf] using! storage.2
  have clear := (replace_reservation _ id newPrice replacePre replaceMiddle replacePost
    replacePreFrame replaceMiddleFrame replacePostFrame).trans
    (partial_reservation s id pre middle post updates postFrame)
  obtain ⟨backs, total, fits, cleared, final, boundary⟩ :=
    ready_committed before after preview writers removed suffix (fun _ => storage.1) clear readAfter
  exact ⟨backs, total, fits, cleared, final,
    boundary.elim (fun h => (nonzero h.2).elim) And.left⟩

end Inv09.ReadyRead
