import ServiceFrame
import WriterHistory

namespace Inv09.Catalogue

open Mutation Service ServiceFrame WriterHistory

/-- One observed index state. Cursors are the reads of roots[0], _currentRoot()
and roots[nextBatch]. Position IDs and node mapping keys have different roles. -/
structure Snapshot where
  roots : Roots
  words : NodeWords
  activeCursor : Nat
  currentCursor : Nat
  nextCursor : Nat
  nodeOf : Nat → Nat
  positionId : Nat → Nat
  batchOf : Nat → Nat
  reservedReduction : Nat → Nat
  importsOpen : Bool
  active : RepresentsRoot words activeCursor roots.active
  current : RepresentsRoot words currentCursor roots.current
  next : RepresentsRoot words nextCursor roots.next
  activeOrdered : rootOrdered roots.active
  currentOrdered : rootOrdered roots.current
  nextOrdered : rootOrdered roots.next
  positionBound : ∀ leaf ∈ roots.leaves,
    positionId leaf.id ≠ 0 ∧ nodeOf (positionId leaf.id) = leaf.id
  uniqueNode : ∀ a b, nodeOf a ≠ 0 → nodeOf a = nodeOf b → a = b

/-- The REP word shares the node read used for eligibility and preview. -/
def Snapshot.repOf (s : Snapshot) (node : Nat) : Nat := s.words node 3

/-- One local segment of one ledger execution, with demand and price captured
after any caller checkpoint. Request and Ready use different segment cuts. -/
structure Trace where
  before : Snapshot
  after : Snapshot
  id : Nat
  accepted : Nat
  demand : Nat
  multiplier : Nat

/-- Observations of the three cursor calls and the two checked uint256 adds.
`retained` selects the mode of the two queued cohorts. -/
structure Query (s : Snapshot) (price : Nat) (retained : Bool) (total : Nat) where
  a : Nat
  c : Nat
  n : Nat
  first : Nat
  activeFuel : Nat
  currentFuel : Nat
  nextFuel : Nat
  active : cursorQuery s.words price false activeFuel s.activeCursor 0 = some a
  current : cursorQuery s.words price retained currentFuel s.currentCursor 0 = some c
  next : cursorQuery s.words price retained nextFuel s.nextCursor 0 = some n
  firstTwo : Word.add a c = some first
  all : Word.add first n = some total

private theorem Query.value {s price retained total} (q : Query s price retained total) :
    total = rootEligible price false s.roots.active +
      rootEligible price retained s.roots.current + rootEligible price retained s.roots.next := by
  rw [checked_cohort_total q.firstTwo q.all, root_query_value s.active q.active,
    root_query_value s.current q.current, root_query_value s.next q.next]

private def Query.fullRead {s price total} (q : Query s price false total) :
    FullRead s.words price s.roots.active s.roots.current s.roots.next total :=
  ⟨q.a, q.c, q.n, q.first,
    ⟨s.activeCursor, q.activeFuel, s.active, q.active, s.activeOrdered⟩,
    ⟨s.currentCursor, q.currentFuel, s.current, q.current, s.currentOrdered⟩,
    ⟨s.nextCursor, q.nextFuel, s.next, q.next, s.nextOrdered⟩,
    q.firstTwo, q.all⟩

private theorem member_at_root {words cursor root leaf}
    (represented : RepresentsRoot words cursor root) (member : leaf ∈ rootLeaves root) :
    Represents words leaf.id (.leaf leaf) := by
  cases root with
  | none => simp [rootLeaves] at member
  | some tree => exact member_represents represented member

private theorem Snapshot.member_read {s : Snapshot} {leaf : Leaf} (member : leaf ∈ s.roots.leaves) :
    Represents s.words leaf.id (.leaf leaf) := by
  simp only [Roots.leaves, liveLeaves, List.mem_append] at member
  rcases member with (active | current) | next
  · exact member_at_root s.active active
  · exact member_at_root s.current current
  · exact member_at_root s.next next

private theorem Snapshot.lookup {s : Snapshot} {id : Nat} {leaf : Leaf}
    (member : leaf ∈ s.roots.leaves) (selected : leaf.id = s.nodeOf id) :
    s.positionId leaf.id = id := by
  have bound := (s.positionBound leaf member).2
  have live : leaf.id ≠ 0 := by
    cases s.member_read member
    assumption
  exact s.uniqueNode _ _ (by rwa [bound]) (bound.trans selected)

/-- Agreement of the position-keyed committed writer projection with the
incoming live storage words. Lookup and key validity are derived separately. -/
structure Writers (t : Trace) where
  book : Book
  history : History t.multiplier book
  live : ∀ leaf ∈ t.before.roots.leaves,
    (book (t.before.positionId leaf.id)).bind Entry.liveWords =
      some ⟨t.before.repOf leaf.id, storedWeight t.before.words false leaf.id,
        t.before.words leaf.id Source.priceOffset⟩

private theorem Writers.key {t : Trace} (writers : Writers t) {leaf : Leaf}
    (member : leaf ∈ t.before.roots.leaves) :
    WriterKey t.multiplier (t.before.repOf leaf.id) leaf.commitment leaf.price := by
  have observed := writers.live leaf member
  have read := t.before.member_read member
  rw [read.weight_read false, read.min_read] at observed
  change _ = some (EconomicWords.mk _ leaf.commitment leaf.price) at observed
  cases h : writers.book (t.before.positionId leaf.id) with
  | none => simp [h] at observed
  | some entry =>
    -- The history uses external position IDs. Only the ID changes in this view.
    let positionLeaf := { leaf with id := t.before.positionId leaf.id }
    exact writers.history.incomingKey (leaf := positionLeaf) h (by simpa [h] using observed)

/-- Physical readbacks needed across an edit that leaves the selected leaf live.
The forward map plus endpoint leaf membership determines the inverse public ID. -/
structure LiveFrame (t : Trace) (node : Nat) : Prop where
  nodeRead : t.after.nodeOf t.id = node
  repRead : t.after.repOf node = t.before.repOf node

private theorem LiveFrame.readback {t : Trace} {leaf : Leaf}
    (frame : LiveFrame t leaf.id) (live : leaf ∈ t.after.roots.leaves) :
    t.after.positionId leaf.id = t.id ∧ t.after.repOf leaf.id = t.before.repOf leaf.id :=
  ⟨t.after.lookup live frame.nodeRead.symm, frame.repRead⟩

structure Request (t : Trace) (leaf : Leaf) (target : Nat) where
  liveFrame : LiveFrame t leaf.id
  bypass : Option Tree
  detach : Detach (t.before.nodeOf t.id) leaf t.before.roots.active bypass
  repairActive : RepairRoot bypass t.after.roots.active
  repairNext : RepairRoot
    (some (insertRoot t.before.positionId {leaf with retainedCommitment := target}
      t.before.roots.next)) t.after.roots.next
  current : t.after.roots.current = t.before.roots.current
  reduces : Source.requestReduces leaf.commitment target
  reservation : Source.requestReduction leaf.commitment target =
    some (t.after.reservedReduction t.id)

/-- The queued request changes only the selected leaf's cohort and retained
weight. Checked endpoint queries give the exact fixed-price admission delta. -/
theorem request_removes_only_reduction {t : Trace} {leaf : Leaf} {target old new : Nat}
    (edit : Request t leaf target)
    (before : Query t.before t.accepted true old)
    (after : Query t.after t.accepted true new) :
    t.before.positionId leaf.id = t.id ∧
    (t.after.positionId leaf.id = t.id ∧ t.after.repOf leaf.id = t.before.repOf leaf.id) ∧
    RequestTrees leaf target t.before.roots.active t.before.roots.next
      t.after.roots.active t.after.roots.next ∧
    t.after.roots.current = t.before.roots.current ∧
    t.after.reservedReduction t.id = leaf.commitment - target ∧
    (∃ others, t.before.roots.leaves.Perm (leaf :: others) ∧
      t.after.roots.leaves.Perm ({leaf with retainedCommitment := target} :: others)) ∧
    new + (if t.accepted ≤ leaf.price then t.after.reservedReduction t.id else 0) = old := by
  have trees := requestTrees_of_edits t.before.positionId edit.detach
    edit.repairActive edit.repairNext t.before.activeOrdered t.before.nextOrdered
  have member : leaf ∈ t.before.roots.leaves := by
    simp only [Roots.leaves, liveLeaves, List.mem_append]
    exact Or.inl (Or.inl (trees.detach.mem_iff.mpr (by simp)))
  have reservedValue := (Word.sub_value edit.reservation).2
  refine ⟨t.before.lookup member edit.detach.selected,
    ?_, trees, edit.current, reservedValue, ?_, ?_⟩
  · apply LiveFrame.readback (leaf := {leaf with retainedCommitment := target}) edit.liveFrame
    simp only [Roots.leaves, liveLeaves, List.mem_append]
    exact Or.inr (trees.insert.mem_iff.mpr (by simp))
  · refine ⟨rootLeaves t.after.roots.active ++ rootLeaves t.before.roots.current ++
      rootLeaves t.before.roots.next, ?_, ?_⟩
    · exact (trees.detach.append_right _).append_right _
    · simp only [Roots.leaves, liveLeaves, edit.current]
      exact (trees.insert.append_left _).trans List.perm_middle
  · have delta := request_transition_of_edits (price := t.accepted) t.before.positionId
      edit.detach edit.repairActive edit.repairNext t.before.activeOrdered t.before.nextOrdered
      edit.reduces t.before.roots.current
    rw [after.value, before.value, edit.current, reservedValue]
    exact delta

structure Ready (t : Trace) (leaf : Leaf) (healthy boundary : Nat) where
  liveFrame : leaf.retainedCommitment ≠ 0 → LiveFrame t leaf.id
  rest : Roots
  removed : QueuedRemoval (t.before.nodeOf t.id) leaf (promote t.before.roots) rest
  suffix : ReadySuffix t.before.positionId (t.before.nodeOf t.id) leaf
    (t.before.repOf leaf.id) t.multiplier rest t.after.roots boundary
  ahead : Nat
  reduction : Nat
  subtracted : Word.sub leaf.commitment leaf.retainedCommitment = some reduction
  ready : previewStatus t.before.importsOpen (t.before.batchOf t.id) leaf.commitment healthy
    t.demand ahead leaf.price t.accepted reduction = .ready

/-- The preview and physical edits select the same incoming node. The
committed writer history determines its incoming price certificate. -/
theorem ready_completion_preserves_backing {t : Trace} {leaf : Leaf} {healthy boundary : Nat}
    (writers : Writers t)
    (edit : Ready t leaf healthy boundary)
    (read : Query t.before t.accepted false healthy) :
    t.demand ≤ eligibleSum t.accepted false t.after.roots.leaves ∧
    t.before.roots.leaves.Perm (leaf :: edit.rest.leaves) ∧
    FinalTree leaf (t.before.repOf leaf.id) t.multiplier edit.rest.leaves t.after.roots.leaves ∧
    (leaf.retainedCommitment ≠ 0 → t.after.positionId leaf.id = t.id ∧
      t.after.repOf leaf.id = t.before.repOf leaf.id) ∧
    (boundary = 0 ∧ leaf.retainedCommitment = 0 ∨
      boundary = t.id ∧ leaf.retainedCommitment ≠ 0) := by
  obtain ⟨selected, listed⟩ := edit.removed.frame
  rw [promote_leaves] at listed
  have member : leaf ∈ t.before.roots.leaves := listed.mem_iff.mpr (by simp)
  have lookup := t.before.lookup member selected
  have requested : t.before.positionId (t.before.nodeOf t.id) = t.id := by
    simpa only [← selected] using lookup
  have nonzero : t.id ≠ 0 := by
    simpa only [lookup] using (t.before.positionBound leaf member).1
  let physical : ReadyEdit t.before.positionId t.id (t.before.nodeOf t.id) leaf
      (t.before.repOf leaf.id) t.multiplier t.before.roots t.after.roots boundary :=
    ⟨requested, nonzero, edit.rest, edit.removed, edit.suffix⟩
  obtain ⟨_, incoming, final, branch⟩ := physical.frame
  refine ⟨ready_service_preserves_demand physical read.fullRead (fun _ _ => writers.key member)
    edit.subtracted edit.ready, incoming, final, ?_, branch⟩
  intro survives
  cases final with
  | full zero _ => exact (survives zero).elim
  | @retained price _ _ perm =>
    exact LiveFrame.readback (leaf := partialBoundary leaf price) (edit.liveFrame survives)
      (perm.mem_iff.mpr (by simp))

/-- Equal prices route by public ID. Node keys increase in the opposite order. -/
example :
    let l : Nat → Tree := fun node => .leaf ⟨node, 7, 1, 0⟩
    let x : Leaf := ⟨80, 7, 1, 0⟩
    insert (fun node => 100 - node) x (.branch (l 90) (.branch (l 70) (l 60))) =
      .branch (.branch (l 90) (l 80)) (.branch (l 70) (l 60)) := by rfl

/-- Public ID 35 lies between the right branch's first and last public IDs. -/
example :
    let l : Nat → Tree := fun node => .leaf ⟨node, 7, 1, 0⟩
    let x : Leaf := ⟨65, 7, 1, 0⟩
    insert (fun node => 100 - node) x (.branch (l 90) (.branch (l 70) (l 60))) =
      .branch (l 90) (.branch (.branch (l 70) (l 65)) (l 60)) := by rfl

example {t : Trace} {leaf : Leaf} (live : leaf ∈ t.after.roots.leaves)
    (changed : t.after.positionId leaf.id ≠ t.id ∨
      t.after.repOf leaf.id ≠ t.before.repOf leaf.id) : ¬ LiveFrame t leaf.id := by
  intro frame
  have observed := frame.readback live
  exact changed.elim (fun h => h observed.1) (fun h => h observed.2)

end Inv09.Catalogue
