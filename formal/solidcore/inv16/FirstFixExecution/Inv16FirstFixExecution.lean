import Inv16SetterTrace

set_option warningAsError true

namespace Inv16FreshRoot.FirstFixExecution

open Getter QuestionMap SetterStorage
open SetterTrace (Cursor Result Slot address physicalWrites)
open AlreadyFixed (Universe)
open CoordinatorStorage (assignRoot assignedRoot childKey publicRead readRoot rootSlot)
open Inv16Coordinator (encode raw)
open Lineage (Outcome Reads storedWord)

private abbrev fixedTree := CoordinatorStorage.Layout.fixedTree

def replay (before : Storage) (base : Word) (writes : SetterTrace.Writes) : Storage :=
  (writes.map fun (tag, word) => (address base tag, word)).foldl writeWord before

/-- Check only the operands used by the source at this read site. -/
def keyAgrees (storage : Storage) (base : Word) (tree : DecodedStore) (id : Nat) : Prop :=
  (readRow storage (treeBase base) (BitVec.ofNat 64 id)).key.toNat = (tree.nodes id).key

instance (storage base tree id) : Decidable (keyAgrees storage base tree id) :=
  inferInstanceAs (Decidable (_ = _))

def branchAgrees (storage : Storage) (base : Word) (tree : DecodedStore) (id : Nat) : Prop :=
  let actual := readRow storage (treeBase base) (BitVec.ofNat 64 id)
  actual.left.toNat = (tree.nodes id).left ∧ actual.right.toNat = (tree.nodes id).right ∧
    actual.bit.toNat = (tree.nodes id).bit

instance (storage base tree id) : Decidable (branchAgrees storage base tree id) :=
  inferInstanceAs (Decidable (_ = _ ∧ _ = _ ∧ _ = _))

/-- Descent runs on the packed snapshot after the question-index indexLog.
The ghost checks justify the projected operand values at each visit. -/
def descend (storage : Storage) (base : Word) (tree : DecodedStore) (key : Nat) :
    Nat → Nat → Option (List Nat × Nat)
  | 0, _ => none
  | fuel + 1, root => by
    letI : Decidable (stopsHere tree key root) := by
      unfold stopsHere
      infer_instance
    exact if root = 0 ∨ (keyAgrees storage base tree root ∧ branchAgrees storage base tree root) then
      if stopsHere tree key root then some ([], root)
      else (descend storage base tree key fuel (selected (tree.nodes root) key)).map
        (fun (path, stop) => (root :: path, stop))
    else none

private theorem descend_refines {storage base tree key fuel root found}
    (h : descend storage base tree key fuel root = some found) :
    SetterTrace.descend tree key fuel root = some found := by
  induction fuel generalizing root found with
  | zero => simp [descend] at h
  | succ fuel ih =>
    by_cases reads : root = 0 ∨ (keyAgrees storage base tree root ∧ branchAgrees storage base tree root)
    · by_cases stop : stopsHere tree key root
      · simpa [descend, SetterTrace.descend, reads, stop] using h
      · cases next : descend storage base tree key fuel (selected (tree.nodes root) key) with
        | none => simp [descend, reads, stop, next] at h
        | some pair =>
          simpa [SetterTrace.descend, stop, ih next] using
            (show (some pair).map (fun (path, stop) => (root :: path, stop)) = some found from
              by simpa [descend, reads, stop, next] using h)
    · simp [descend, reads] at h

/-- Allocate from the current packed counter and emit the grouped row stores.
The two neighbor checks justify canonicalizing the packed read-modify-writes
against the entry snapshot. They are checked before emitting each block. -/
def alloc (before : Storage) (base : Word) (c : Cursor) (row : StorageNode) : Option Cursor := do
  let current := replay before base c.writes
  let count := (field 64 (current (nodeCounter base)) Layout.lastIdByte).toNat
  if count ≠ c.tree.lastId then none else
    let id ← checkedIncrement count
    let links := address base (.row id .links)
    if (current (nodeCounter base)).extractLsb' 64 192 ≠
        (before (nodeCounter base)).extractLsb' 64 192 ∨
       (current links).extractLsb' 144 112 ≠ (before links).extractLsb' 144 112 then none
    else
      return ⟨id, ⟨id, fun other => if other = id then row else c.tree.nodes other⟩,
        c.writes ++ SetterTrace.rowWrites current base id row⟩

private theorem alloc_refines {before base c row out}
    (h : alloc before base c row = some out) :
    SetterTrace.alloc before base c row = some out := by
  unfold alloc at h
  dsimp only at h
  split at h
  · contradiction
  · rename_i count
    have eq := Classical.not_not.mp count
    rw [eq] at h
    cases inc : checkedIncrement c.tree.lastId with
    | none => simp [inc] at h
    | some id =>
      simp [inc] at h
      obtain ⟨⟨countBits, linkBits⟩, result⟩ := h
      have block : SetterTrace.rowWrites (replay before base c.writes) base id row =
          SetterTrace.rowWrites before base id row := by
        simp only [SetterTrace.rowWrites, replaceLow64, replaceLinks, countBits, linkBits]
      simp [SetterTrace.alloc, allocate, inc, ← block, result]

def join (before : Storage) (base : Word) (c : Cursor) (left right : Nat) : Option Cursor :=
  if left = 0 then some { c with root := right }
  else if right = 0 then some { c with root := left }
  else if keyAgrees (replay before base c.writes) base c.tree left ∧
      keyAgrees (replay before base c.writes) base c.tree right ∧
      address base (.row right .key) ≠ nodeCounter base then
    let first := (c.tree.nodes left).key
    alloc before base c ⟨first, 0, left, right,
      (Nat.log2 (first ^^^ (c.tree.nodes right).key) + 1) % (2 ^ 16)⟩
  else none

private theorem join_refines {before base c left right out}
    (h : join before base c left right = some out) :
    SetterTrace.join before base c left right = some out := by
  by_cases l : left = 0
  · simpa [join, SetterTrace.join, l] using h
  by_cases r : right = 0
  · simpa [join, SetterTrace.join, l, r] using h
  simp only [join, SetterTrace.join, ite_eq_right l, ite_eq_right r] at h ⊢
  split at h
  · exact alloc_refines h
  · contradiction

def seed (before : Storage) (base : Word) (c : Cursor) (stop key value : Nat) : Option Cursor := do
  let leaf ← alloc before base c ⟨key, value, 0, 0, 0⟩
  -- Solidity rereads the stopped key after allocating the leaf.
  if stop = 0 ∨ keyAgrees (replay before base leaf.writes) base c.tree stop then
    if stop = 0 ∨ (c.tree.nodes stop).key = key then
      return leaf
    else if key < (c.tree.nodes stop).key then
      join before base leaf leaf.root stop
    else
      join before base leaf stop leaf.root
  else none

private theorem seed_refines {before base c stop key value out}
    (h : seed before base c stop key value = some out) :
    SetterTrace.seed before base c stop key value = some out := by
  cases leaf : alloc before base c ⟨key, value, 0, 0, 0⟩ with
  | none => simp [seed, leaf] at h
  | some next =>
    simp [seed, leaf] at h
    simp [SetterTrace.seed, alloc_refines leaf]
    split at h
    · rename_i condition
      simpa only [condition, ite_true] using h.2
    · rename_i condition
      simp only [condition, ite_false]
      have ordered := h.2
      split at ordered <;> rename_i order <;> simpa only [order, ite_true, ite_false] using join_refines ordered

def pop (before : Storage) (base : Word) (key parent : Nat) (c : Cursor) : Option Cursor :=
  if branchAgrees (replay before base c.writes) base c.tree parent then
    let row := c.tree.nodes parent
    if key.testBit (row.bit - 1) then join before base c row.left c.root
    else join before base c c.root row.right
  else none

private theorem pop_refines {before base key parent c out}
    (h : pop before base key parent c = some out) :
    SetterTrace.pop before base key parent c = some out := by
  simp only [pop] at h
  split at h
  · simp only [SetterTrace.pop]
    split at h <;> rename_i side <;> simpa only [side, ite_true, ite_false] using! join_refines h
  · contradiction

def pops (before : Storage) (base : Word) (key : Nat) : List Nat → Cursor → Option Cursor
  | [], c => some c
  | parent :: tail, c => do
    let next ← pop before base key parent c
    pops before base key tail next

private theorem pops_refines {before base key parents c out}
    (h : pops before base key parents c = some out) :
    SetterTrace.pops before base key parents c = some out := by
  induction parents generalizing c with
  | nil => exact h
  | cons parent tail ih =>
    cases next : pop before base key parent c with
    | none => simp [pops, next] at h
    | some middle =>
      simpa [SetterTrace.pops, pop_refines next] using ih (by simpa [pops, next] using h)

def run (before : Storage) (base q value : Word) (s : State) (root : Root) : Option Result := do
  if value = 0 then none else
    let index := (readIndex before base q).toNat
    if index ≠ s.indices.index q.toNat then none else
      if index = 0 ∧ ((field 64 (before (indexCounter base)) 0).toNat ≠ s.indices.lastIndex ∨
          indexSlot base q = indexCounter base) then
        none
      else
        let (key, indices) ← assignIndex s.indices q.toNat
        let indexLog := SetterTrace.indexWrites before base q s.indices key
        let (path, stop) ← descend (replay before base indexLog) base s.tree key 257 root.toNat
        let initial ← seed before base ⟨root.toNat, s.tree, indexLog⟩ stop key value.toNat
        let final ← pops before base key path.reverse initial
        return ⟨indices, final⟩

set_option maxHeartbeats 600000 in
theorem run_refines {before base q value s root out}
    (h : run before base q value s root = some out) :
    SetterTrace.run before base q value s root = some out := by
  unfold run at h
  dsimp only at h
  split at h
  · contradiction
  · rename_i nz
    simp only [SetterTrace.run, ite_eq_right nz]
    split at h
    · contradiction
    split at h
    · contradiction
    cases a : assignIndex s.indices q.toNat with
    | none => simp [a] at h
    | some pair =>
      obtain ⟨key, indices⟩ := pair
      simp [a] at h ⊢
      let indexLog := SetterTrace.indexWrites before base q s.indices key
      cases d : descend (replay before base indexLog) base s.tree key 257 root.toNat with
      | none => simp [indexLog, d] at h
      | some found =>
        obtain ⟨path, stop⟩ := found
        simp only [descend_refines d]
        dsimp
        simp [indexLog, d] at h
        cases b : seed before base ⟨root.toNat, s.tree, indexLog⟩ stop key value.toNat with
        | none => simp [indexLog, b] at h
        | some initial =>
          simp [indexLog, b] at h
          rw [show SetterTrace.seed before base
            ⟨root.toNat, s.tree, SetterTrace.indexWrites before base q s.indices key⟩ stop key
            value.toNat = some initial from seed_refines b]
          dsimp
          cases p : pops before base key path.reverse initial with
          | none => simp [p] at h
          | some final =>
            simpa [pops_refines p] using (show some (⟨indices, final⟩ : Result) = some out from by
              simpa [p] using h)

/-- A reached first-fix tail. The question is the second projection of the
parent's Zoltar universe reply, supplied at this source boundary. -/
def prepare (before : Storage) (s : State) (parent : Universe)
    (forkQuestion : Universe → Word) (proposal : Outcome) : Option (Result × Storage) := do
  let root := readRoot before parent
  let q := forkQuestion parent
  let word ← runQuestion before fixedTree q 257 root
  if word ≠ 0 then none else
    let out ← run before fixedTree q (raw proposal + 1) s root
    let child := childKey parent (raw proposal)
    let storage := replay before fixedTree out.cursor.writes
    return (out, assignRoot storage child (BitVec.ofNat 64 out.cursor.root))

private theorem prepare_result {before s parent forkQuestion proposal out final}
    (h : prepare before s parent forkQuestion proposal = some (out, final)) :
    runQuestion before fixedTree (forkQuestion parent) 257 (readRoot before parent) = some 0 ∧
    run before fixedTree (forkQuestion parent) (encode (some proposal))
      s (readRoot before parent) = some out ∧
    final = assignRoot (SetterTrace.commit fixedTree before out)
      (childKey parent (raw proposal)) (BitVec.ofNat 64 out.cursor.root) := by
  simp only [prepare, (Inv16Coordinator.encodedWrite proposal).2] at h
  cases get : runQuestion before fixedTree (forkQuestion parent) 257 (readRoot before parent) with
  | none => simp [get] at h
  | some word =>
    by_cases zero : word = 0
    · subst word
      cases setter : run before fixedTree (forkQuestion parent) (encode (some proposal))
          s (readRoot before parent) with
      | none => simp [get, setter] at h
      | some found =>
        simp [get, setter] at h
        obtain ⟨rfl, rfl⟩ := h
        exact ⟨rfl, rfl, rfl⟩
    · simp [get] at h
      exact (zero h.1).elim

/-- The selected control tail calls the checked setter and installs exactly
the returned root. The physical result follows from the same execution. -/
theorem control {before s parent forkQuestion proposal out final}
    (reached : prepare before s parent forkQuestion proposal = some (out, final)) :
    let root := readRoot before parent
    let question := forkQuestion parent
    let child := childKey parent (raw proposal)
    let next := BitVec.ofNat 64 out.cursor.root
    let setter := fun storage root q word =>
      (run storage fixedTree q word s root).map (fun r => (SetterTrace.commit fixedTree storage r,
        BitVec.ofNat 64 r.cursor.root))
    ∃ result, AlreadyFixed.prepareTail (Readback.physicalMap fixedTree setter) before
      (readRoot before) forkQuestion parent child (raw proposal) = some result ∧
      result.actions = [.get root question, .set root question (encode (some proposal)),
        .assignFixedRoot child next] ∧
      result.fixedRoots child = readRoot final child := by
  obtain ⟨guard, ran, installed⟩ := prepare_result reached
  have encoded := Inv16Coordinator.encodedWrite proposal
  simp only [AlreadyFixed.prepareTail, Readback.physicalMap, guard]
  have below : raw proposal ≠ BitVec.ofNat 256 (2 ^ 256 - 1) := encoded.1
  simp at below
  simp [below, show raw proposal + 1#256 = encode (some proposal) from encoded.2, ran,
    installed, assignedRoot]

/-- The coordinator's packed assignment modifies the root field and
preserves the neighboring fields as they stood when the setter returned. -/
theorem childPacked {before s parent forkQuestion proposal out final}
    (reached : prepare before s parent forkQuestion proposal = some (out, final)) :
    let slot := rootSlot (childKey parent (raw proposal))
    let packed := SetterTrace.commit fixedTree before out slot
    (final slot).extractLsb' 0 176 = packed.extractLsb' 0 176 ∧
      (final slot).extractLsb' 240 16 = packed.extractLsb' 240 16 := by
  obtain ⟨_, _, installed⟩ := prepare_result reached
  simp only [installed, assignRoot]
  exact CoordinatorStorage.replaceNeighbors _ _

/-- Extends an existing question lineage by a reached first-fix edge. -/
private theorem appendEdge {s t u : State} {root tip next : Nat}
    {edges : List Lineage.Edge} {edge : Lineage.Edge}
    (path : Lineage.Path s root edges t tip) (step : Lineage.Prepare t tip edge u next) :
    Lineage.Path s root (edges ++ [edge]) u next := by
  induction path with
  | nil => exact .advance step .nil
  | advance first _ ih => exact .advance first (ih step)
  | interleave history _ ih => exact .interleave history (ih step)

private theorem fitsRaw {before s base}
    (rawRows : s = decodeTree before (treeBase base)) (id : Nat) : RowFits (s.nodes id) := by
  rw [rawRows]
  exact ⟨BitVec.isLt _, BitVec.isLt _, BitVec.isLt _, BitVec.isLt _, BitVec.isLt _⟩

/-- The branch pointer must be separate from every executed setter write and
from the selected child pointer. Map-wide separation is expressed separately. -/
def BranchSeparate (base : Word) (out : Result) (child other : Universe) : Prop :=
  rootSlot other ≠ rootSlot child ∧
    ∀ write ∈ physicalWrites base out, rootSlot other ≠ write.1

private theorem effectsOutside {slot writes}
    (away : ∀ write ∈ writes, slot ≠ write.1) : effectsOf writes slot = none := by
  induction writes with
  | nil => rfl
  | cons write tail ih =>
    simp [effectsOf, ih (fun w atTail => away w (List.mem_cons_of_mem _ atTail)), away write (by simp)]

theorem correspondence {origin s : State} {edges : List Lineage.Edge}
    {before final : Storage} {parent : Universe} {forkQuestion : Universe → Word}
    {proposal : Outcome} {out : Result}
    (history : History State.empty origin)
    (lineage : Lineage.Path origin 0 edges s (readRoot before parent).toNat)
    (rawRows : s.tree = decodeTree before (treeBase fixedTree))
    (pre : CoordinatorStorage.StorageRep s before) (counters : CounterRep s before fixedTree)
    (reached : prepare before s parent forkQuestion proposal = some (out, final))
    (separate : SetterTrace.Separate fixedTree (forkQuestion parent) s out.state)
    (assignment : AssignmentSeparate out.state fixedTree (childKey parent (raw proposal))) :
    let q := forkQuestion parent
    let child := childKey parent (raw proposal)
    let effects := effectsOf (physicalWrites fixedTree out)
    let next := BitVec.ofNat 64 out.cursor.root
    SetterEffects s out.state before effects fixedTree q ∧
    final = assignRoot (applyEffects before effects) child next ∧
    readRoot final child = next ∧
    CoordinatorStorage.StorageRep out.state final ∧
    CounterRep out.state final fixedTree ∧
    publicRead final child q = some (Composition.publicValue (some proposal)) ∧
    Lineage.Path origin 0 (edges ++ [(q.toNat, proposal)]) out.state
      (readRoot final child).toNat ∧
    (∀ query, publicRead final child query = some (Composition.publicValue
      (Lineage.firstProposal query.toNat (edges ++ [(q.toNat, proposal)])))) ∧
    (∀ other query (old : Option Outcome),
      BranchSeparate fixedTree out child other →
      ValidInput s.tree (readRoot before other).toNat →
      Reads s (readRoot before other).toNat query.toNat (storedWord old) →
      readRoot final other = readRoot before other ∧
      publicRead final other query = publicRead before other query) := by
  obtain ⟨guard, executed, finalEq⟩ := prepare_result reached
  have success := run_refines executed
  obtain ⟨_, rootValid, _, _⟩ := CoordinatorStorage.firstProposalPublic history lineage
  have valid := (lineage.firstWriteFromValid (initializedHistoryValid history) (.inl rfl)
    (old := none) (Lineage.emptyRootReads origin (forkQuestion parent).toNat)).1
  obtain ⟨step, width, writes⟩ :=
    SetterTrace.certificate valid rootValid (fitsRaw rawRows) success separate
  have encoded : (encode (some proposal)).toNat = storedWord (some proposal) :=
    Nat.mod_eq_of_lt (FirstWrite.encodedInRange proposal)
  have exactRoot : (BitVec.ofNat 64 out.cursor.root).toNat = out.cursor.root :=
    Nat.mod_eq_of_lt width
  rw [encoded, ← exactRoot] at step
  let q := forkQuestion parent
  let child := childKey parent (raw proposal)
  let next := BitVec.ofNat 64 out.cursor.root
  let effects := effectsOf (physicalWrites fixedTree out)
  have miss : Reads s (readRoot before parent).toNat q.toNat 0 := by
    have prior := Lineage.decodedCatalogue.1 (q := q.toNat) history lineage
    have read := Readback.physicalRead pre rootValid prior
    have zero := Option.some.inj (read.symm.trans guard)
    have absent : Lineage.firstProposal q.toNat edges = none := by
      cases first : Lineage.firstProposal q.toNat edges with
      | none => rfl
      | some firstOutcome =>
        exact (Inv16Coordinator.encodedFixed firstOutcome (first ▸ zero)).elim
    simpa [absent, storedWord] using prior
  have afterEq : final = assignRoot (applyEffects before effects) child next :=
    finalEq.trans (congrArg (fun storage => assignRoot storage child next)
      (applyEffectsOf before (physicalWrites fixedTree out)).symm)
  have childRoot : readRoot final child = next := afterEq ▸ assignedRoot _ _ _
  have post := SetterStorage.postRepresentation valid pre counters step writes
  obtain ⟨finalRep, finalCounters⟩ :=
    assignmentPreserves (root := next) post.1 post.2 assignment
  have extended := appendEdge lineage (Lineage.Prepare.set miss step)
  have atChild : (readRoot final child).toNat = next.toNat := congrArg BitVec.toNat childRoot
  have extended' := atChild.symm ▸ extended
  have fixed := (SetterTrace.firstFix valid rootValid rawRows pre counters miss success separate assignment).2
  refine ⟨writes, afterEq, childRoot, afterEq ▸ finalRep, afterEq ▸ finalCounters,
    finalEq ▸ fixed, extended', ?_, ?_⟩
  · have observe := (CoordinatorStorage.firstProposalPublic history extended').2.2.2
    exact fun query => observe final child query (afterEq ▸ finalRep) rfl
  · intro other query old away oldValid prior
    have pointer := retainedBranch (before := before) (effectsOutside away.2) (next := next) away.1
    have stable := retainedRead valid pre counters step writes oldValid prior
    refine ⟨afterEq ▸ pointer, ?_⟩
    have validAfter := Composition.historyValidInput (.snoc .refl step) valid oldValid
    obtain ⟨shape, represented, _⟩ := Readback.representedHeight oldValid
    obtain ⟨bound, reads⟩ := prior
    have kept : Reads out.state (readRoot before other).toNat query.toNat (storedWord old) := by
      refine ⟨max bound shape.height, fun fuel enough => ?_⟩
      rw [(step.questionUpdate valid).2.2.2.2 _ _ represented fuel (by omega) query.toNat]
      exact reads fuel (by omega)
    rw [afterEq]
    simp only [publicRead, effects, child, pointer]
    rw [Readback.physicalRead finalRep validAfter kept, ← Readback.physicalRead post.1 validAfter kept]
    rw [stable]

#print axioms run_refines
#print axioms control
#print axioms childPacked
#print axioms correspondence

end Inv16FreshRoot.FirstFixExecution
