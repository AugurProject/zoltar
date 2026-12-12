import Inv16Catalogue

set_option warningAsError true

namespace Inv16FreshRoot.SetterStorage

open Getter
open Getter.Layout
open QuestionMap

def treeBase (base : Word) : Word := base + Layout.tree
def nodeCounter (base : Word) : Word := treeBase base + Layout.lastId
def indexCounter (base : Word) : Word := base + 3
def indexSlot (base question : Word) : Word := Getter.mappingSlot question (base + Layout.indices)
def rowBase (base : Word) (id : Nat) : Word :=
  Getter.mappingSlot ((BitVec.ofNat 64 id).zeroExtend 256) (treeBase base + Layout.nodes)

private theorem rowBase_eq (base : Word) (id : Nat) :
    rowBase base id =
      Getter.mappingSlot ((BitVec.ofNat 64 id).zeroExtend 256) (treeBase base + Layout.nodes) :=
  rfl

private theorem indexSlot_eq (base q : Word) :
    indexSlot base q = Getter.mappingSlot q (base + Layout.indices) := rfl

def rowSlots (base : Word) (id : Nat) : List Word :=
  [rowBase base id + Layout.key, rowBase base id + Layout.value, rowBase base id + Layout.links]

def replaceLow64 (word : Word) (value : Nat) : Word :=
  word.extractLsb' 64 192 ++ BitVec.ofNat 64 value

def replaceLinks (word : Word) (row : StorageNode) : Word :=
  word.extractLsb' 144 112 ++ BitVec.ofNat 16 row.bit ++
    BitVec.ofNat 64 row.right ++ BitVec.ofNat 64 row.left

private theorem field_eq_extract (width : Nat) (word : Word) (byte : Nat) :
    Getter.field width word byte = word.extractLsb' (8 * byte) width := rfl

private theorem readLow64 (word : Word) (n : Nat) :
    Getter.field 64 (replaceLow64 word n) 0 = BitVec.ofNat 64 n := by
  unfold replaceLow64
  rw [field_eq_extract]
  generalize BitVec.ofNat 64 n = v
  change (word.extractLsb' 64 192 ++ v).extractLsb' 0 64 = v
  bv_decide

private theorem readLinks (word : Word) (row : StorageNode) :
    Getter.field 64 (replaceLinks word row) Layout.leftByte = BitVec.ofNat 64 row.left ∧
    Getter.field 64 (replaceLinks word row) Layout.rightByte = BitVec.ofNat 64 row.right ∧
    Getter.field 16 (replaceLinks word row) Layout.bitByte = BitVec.ofNat 16 row.bit := by
  simp only [replaceLinks, field_eq_extract]
  generalize BitVec.ofNat 64 row.left = l
  generalize BitVec.ofNat 64 row.right = r
  generalize BitVec.ofNat 16 row.bit = b
  let packed := word.extractLsb' 144 112 ++ b ++ r ++ l
  change packed.extractLsb' 0 64 = l ∧ packed.extractLsb' 64 64 = r ∧
    packed.extractLsb' 128 16 = b
  dsimp only [packed]
  bv_decide

/-- Last-word effects of a successful setter, with no effect at slots mapped to none. -/
abbrev Effects := Word → Option Word

def applyEffects (before : Storage) (effects : Effects) : Storage :=
  fun slot => (effects slot).getD (before slot)

/-- Normalize chronological word writes by keeping the last word at each slot. -/
def effectsOf : List (Word × Word) → Effects
  | [], _ => none
  | (address, value) :: tail, slot =>
    (effectsOf tail slot).or (if slot = address then some value else none)

def writeWord (storage : Storage) (write : Word × Word) : Storage :=
  fun slot => if slot = write.1 then write.2 else storage slot

theorem applyEffectsOf (before : Storage) (writes : List (Word × Word)) :
    applyEffects before (effectsOf writes) = writes.foldl writeWord before := by
  induction writes generalizing before with
  | nil => rfl
  | cons write tail ih =>
    obtain ⟨address, value⟩ := write
    rw [List.foldl_cons, ← ih]
    funext slot
    cases last : effectsOf tail slot <;> by_cases atAddress : slot = address <;>
      simp [applyEffects, effectsOf, writeWord, last, atAddress]

def Untouched (effects : Effects) (slots : List Word) : Prop :=
  ∀ slot ∈ slots, effects slot = none

def CounterRep (state : State) (storage : Storage) (base : Word) : Prop :=
  (Getter.field 64 (storage (nodeCounter base)) Layout.lastIdByte).toNat = state.tree.lastId ∧
  (Getter.field 64 (storage (indexCounter base)) 0).toNat = state.indices.lastIndex

def RowFits (row : StorageNode) : Prop :=
  row.key < 2 ^ 256 ∧ row.value < 2 ^ 256 ∧ row.left < 2 ^ 64 ∧
  row.right < 2 ^ 64 ∧ row.bit < 2 ^ 16

/-- The allocated row's two full-word stores and its packed field stores.
    The untouched 112 high bits come from the original word. -/
def WritesRow (before : Storage) (effects : Effects) (base : Word)
    (id : Nat) (row : StorageNode) : Prop :=
  effects (rowBase base id + Layout.key) = some (BitVec.ofNat 256 row.key) ∧
  effects (rowBase base id + Layout.value) = some (BitVec.ofNat 256 row.value) ∧
  effects (rowBase base id + Layout.links) =
    some (replaceLinks (before (rowBase base id + Layout.links)) row)

structure SetterEffects (s t : State) (before : Storage) (effects : Effects)
    (base q : Word) : Prop where
  nodeWrite : effects (nodeCounter base) =
    some (replaceLow64 (before (nodeCounter base)) t.tree.lastId)
  freshRows : ∀ id, s.tree.lastId < id → id ≤ t.tree.lastId →
    RowFits (t.tree.nodes id) ∧ WritesRow before effects base id (t.tree.nodes id)
  retainedRows : ∀ id, 0 < id → id ≤ s.tree.lastId → Untouched effects (rowSlots base id)
  indexWrites : if s.indices.index q.toNat = 0 then
    effects (indexCounter base) =
      some (replaceLow64 (before (indexCounter base)) (s.indices.lastIndex + 1)) ∧
    effects (indexSlot base q) =
      some (replaceLow64 (before (indexSlot base q)) (s.indices.lastIndex + 1))
    else Untouched effects [indexCounter base, indexSlot base q]
  retainedIndices : ∀ other : Word, other ≠ q → effects (indexSlot base other) = none

private theorem readWrittenRow {before : Storage} {effects : Effects} {base : Word}
    {id : Nat} {row : StorageNode} (fits : RowFits row)
    (writes : WritesRow before effects base id row) :
    (Getter.readRow (applyEffects before effects) (treeBase base) (BitVec.ofNat 64 id)).toModel =
      row := by
  obtain ⟨key, value, left, right, bit⟩ := fits
  obtain ⟨keyWrite, valueWrite, linksWrite⟩ := writes
  obtain ⟨readLeft, readRight, readBit⟩ :=
    readLinks (before (rowBase base id + Layout.links)) row
  cases row
  simp only [Getter.readRow, Getter.Row.toModel, ← rowBase_eq, applyEffects, keyWrite, valueWrite,
    linksWrite, Option.getD_some, readLeft, readRight, readBit, BitVec.toNat_ofNat,
    Nat.mod_eq_of_lt key, Nat.mod_eq_of_lt value, Nat.mod_eq_of_lt left,
    Nat.mod_eq_of_lt right, Nat.mod_eq_of_lt bit]

private theorem readRetainedRow {before : Storage} {effects : Effects} {base : Word}
    {id : Nat} (untouched : Untouched effects (rowSlots base id)) :
    Getter.readRow (applyEffects before effects) (treeBase base) (BitVec.ofNat 64 id) =
      Getter.readRow before (treeBase base) (BitVec.ofNat 64 id) := by
  have key := untouched _ (by simp [rowSlots] : rowBase base id + Layout.key ∈ rowSlots base id)
  have value := untouched _ (by simp [rowSlots] : rowBase base id + Layout.value ∈ rowSlots base id)
  have links := untouched _ (by simp [rowSlots] : rowBase base id + Layout.links ∈ rowSlots base id)
  simp only [Getter.readRow, ← rowBase_eq, applyEffects, key, value, links, Option.getD_none]

private theorem allocateFits {s t : DecodedStore} {row : StorageNode} {id : Nat}
    (success : allocate s row = some (id, t)) : t.lastId < 2 ^ 64 := by
  by_cases room : s.lastId + 1 < 2 ^ 64
  · simp [allocate, checkedIncrement, room] at success
    obtain ⟨_, rfl⟩ := success
    exact room
  · simp [allocate, checkedIncrement, room] at success

private theorem joinFits {s t : DecodedStore} {left right id : Nat}
    (fits : s.lastId < 2 ^ 64) (success : joinUpdate s left right = some (id, t)) :
    t.lastId < 2 ^ 64 := by
  by_cases l : left = 0
  · simp [joinUpdate, l] at success
    exact success.2 ▸ fits
  · by_cases r : right = 0
    · simp [joinUpdate, l, r] at success
      exact success.2 ▸ fits
    · simp only [joinUpdate, ite_eq_right l, ite_eq_right r] at success
      exact allocateFits success

private theorem seedFits {s t : DecodedStore} {stop key value id : Nat}
    (success : insertAtStop s stop key value = some (id, t)) : t.lastId < 2 ^ 64 := by
  cases leaf : leafUpdate s key value with
  | none => simp [insertAtStop, leaf] at success
  | some result =>
    obtain ⟨fresh, middle⟩ := result
    have fits : middle.lastId < 2 ^ 64 := allocateFits leaf
    simp only [insertAtStop, leaf] at success
    split at success
    · obtain ⟨_, rfl⟩ := Option.some.inj success
      exact fits
    · split at success <;> exact joinFits fits success

private theorem popsFit {s t : DecodedStore} {path : List Nat} {key start id : Nat}
    (fits : s.lastId < 2 ^ 64) (success : runPops key path (start, s) = some (id, t)) :
    t.lastId < 2 ^ 64 := by
  induction path generalizing s start with
  | nil =>
    obtain ⟨_, rfl⟩ := Option.some.inj success
    exact fits
  | cons parent tail ih =>
    cases pop : popParent key parent (start, s) with
    | none => simp [runPops, pop] at success
    | some result =>
      obtain ⟨next, middle⟩ := result
      have middleFits : middle.lastId < 2 ^ 64 := by
        simp only [popParent, rebuildAncestor] at pop
        split at pop <;> exact joinFits fits pop
      exact ih middleFits (by simpa [runPops, pop] using success)

theorem postRepresentation {s t : State} {before : Storage} {effects : Effects}
    {base q : Word} {root value next : Nat}
    (valid : s.Valid) (pre : Readback.StorageRep s before base)
    (counters : CounterRep s before base) (step : SetNonzero s root q.toNat value t next)
    (writes : SetterEffects s t before effects base q) :
    Readback.StorageRep t (applyEffects before effects) base ∧
      CounterRep t (applyEffects before effects) base := by
  have rows := (step.questionUpdate valid).2.2.1
  have nodeFits : t.tree.lastId < 2 ^ 64 := by
    cases step with
    | success _ _ _ _ seed pops => exact popsFit (seedFits seed) pops
  have nodeAfter : (Getter.decodeTree (applyEffects before effects) (treeBase base)).lastId =
      t.tree.lastId := by
    change (Getter.field 64 (applyEffects before effects (nodeCounter base)) 0).toNat = _
    simp [applyEffects, writes.nodeWrite, readLow64, Nat.mod_eq_of_lt nodeFits]
  have tree : Getter.TreeStorageRep t.tree (applyEffects before effects) (treeBase base) := by
    funext id
    simp only [allocatedPrefix, nodeAfter]
    split
    · rename_i live
      by_cases retained : id ≤ s.tree.lastId
      · have oldLive : 0 < id ∧ id ≤ s.tree.lastId := ⟨live.1, retained⟩
        have old := congrFun pre.tree id
        have oldCount : (Getter.decodeTree before (treeBase base)).lastId = s.tree.lastId :=
          counters.1
        change allocatedPrefix s.tree id = allocatedPrefix (Getter.decodeTree before (treeBase base)) id at old
        simp only [allocatedPrefix, oldCount, ite_eq_left oldLive] at old
        change some (t.tree.nodes id).decode =
          some (Getter.readRow (applyEffects before effects) (treeBase base)
            (BitVec.ofNat 64 id)).toModel.decode
        rw [readRetainedRow (writes.retainedRows id live.1 retained), rows.2 id live.1 retained]
        exact old
      · obtain ⟨fits, written⟩ := writes.freshRows id (by omega) live.2
        change some (t.tree.nodes id).decode =
          some (Getter.readRow (applyEffects before effects) (treeBase base)
            (BitVec.ofNat 64 id)).toModel.decode
        rw [readWrittenRow fits written]
    · rfl
  cases step with
  | success _ _ assigned _ _ _ =>
    obtain ⟨indexValid, _, _, target, unrelated, _, fresh, reused⟩ :=
      assignIndexSpec valid.1 assigned
    have otherIndex (other : Word) (different : other ≠ q) :
        t.indices.index other.toNat =
          (Getter.readIndex (applyEffects before effects) base other).toNat := by
      have distinct : other.toNat ≠ q.toNat := fun eq => different (BitVec.eq_of_toNat_eq eq)
      rw [unrelated _ distinct, pre.index other]
      simp only [Getter.readIndex, ← indexSlot_eq, applyEffects, writes.retainedIndices other different,
        Option.getD_none]
    refine ⟨⟨tree, ?_⟩, ⟨nodeAfter, ?_⟩⟩
    · intro other
      by_cases same : other = q
      · subst other
        by_cases missing : s.indices.index q.toNat = 0
        · have effect := (ite_eq_left missing ▸ writes.indexWrites).2
          have counter := (fresh missing).2
          have width : s.indices.lastIndex + 1 < 2 ^ 64 := by
            rw [← (fresh missing).1, ← counter]
            exact indexValid.1
          simp [Getter.readIndex, ← indexSlot_eq, applyEffects, effect, readLow64,
            Nat.mod_eq_of_lt width, target, (fresh missing).1]
        · have effect := (ite_eq_right missing ▸ writes.indexWrites) (indexSlot base q) (by simp)
          rw [(reused missing).2, pre.index q]
          simp [Getter.readIndex, ← indexSlot_eq, applyEffects, effect]
      · exact otherIndex other same
    · by_cases missing : s.indices.index q.toNat = 0
      · have effect := (ite_eq_left missing ▸ writes.indexWrites).1
        have counter := (fresh missing).2.trans (fresh missing).1
        have width : s.indices.lastIndex + 1 < 2 ^ 64 := counter ▸ indexValid.1
        simp [applyEffects, effect, readLow64, Nat.mod_eq_of_lt width, counter]
      · have effect := (ite_eq_right missing ▸ writes.indexWrites) (indexCounter base) (by simp)
        rw [(reused missing).2, ← counters.2]
        simp [applyEffects, effect]

open AlreadyFixed (Universe Action prepareTail)
open CoordinatorStorage (assignRoot childKey publicRead readRoot rootSlot)
open Inv16Coordinator (encode raw)
open Lineage (Outcome Reads storedWord)

private abbrev fixedTree := CoordinatorStorage.Layout.fixedTree

/-- The selected child slot is disjoint from the represented map words. -/
structure AssignmentSeparate (s : State) (base : Word) (child : Universe) : Prop where
  nodeCount : nodeCounter base ≠ rootSlot child
  indexCount : indexCounter base ≠ rootSlot child
  rows : ∀ id, 0 < id → id ≤ s.tree.lastId →
    ∀ slot ∈ rowSlots base id, slot ≠ rootSlot child
  indices : ∀ q : Word, indexSlot base q ≠ rootSlot child

theorem assignmentPreserves {state : State} {storage : Storage} {child : Universe}
    {root : Root} (rep : Readback.StorageRep state storage fixedTree)
    (counters : CounterRep state storage fixedTree)
    (separate : AssignmentSeparate state fixedTree child) :
    Readback.StorageRep state (assignRoot storage child root) fixedTree ∧
      CounterRep state (assignRoot storage child root) fixedTree := by
  let edits : Effects := fun slot =>
    if slot = rootSlot child then some (CoordinatorStorage.replaceRoot (storage slot) root)
    else none
  have applied : applyEffects storage edits = assignRoot storage child root := by
    funext slot
    by_cases atChild : slot = rootSlot child <;>
      simp [applyEffects, edits, assignRoot, atChild]
  have frame (slot : Word) (outside : slot ≠ rootSlot child) : edits slot = none :=
    ite_eq_right outside
  have countBefore : (Getter.decodeTree storage (treeBase fixedTree)).lastId = state.tree.lastId :=
    counters.1
  have afterCounters : CounterRep state (assignRoot storage child root) fixedTree :=
    ⟨(congrArg (fun word => (Getter.field 64 word Layout.lastIdByte).toNat)
      (CoordinatorStorage.wordFrame separate.nodeCount)).trans counters.1,
     (congrArg (fun word => (Getter.field 64 word 0).toNat)
      (CoordinatorStorage.wordFrame separate.indexCount)).trans counters.2⟩
  have countAfter : (Getter.decodeTree (assignRoot storage child root) (treeBase fixedTree)).lastId =
      state.tree.lastId := afterCounters.1
  refine ⟨⟨?_, ?_⟩, afterCounters⟩
  · funext id
    have old := congrFun rep.tree id
    change allocatedPrefix state.tree id =
      allocatedPrefix (Getter.decodeTree storage (treeBase fixedTree)) id at old
    change allocatedPrefix state.tree id =
      allocatedPrefix (Getter.decodeTree (assignRoot storage child root) (treeBase fixedTree)) id
    by_cases live : 0 < id ∧ id ≤ state.tree.lastId
    · simp only [allocatedPrefix, countAfter, countBefore, ite_eq_left live] at old ⊢
      have keep := readRetainedRow (before := storage)
        (fun slot member => frame slot (separate.rows id live.1 live.2 slot member))
      rw [applied] at keep
      exact old.trans (congrArg (fun row : Getter.Row => some row.toModel.decode) keep).symm
    · simp only [allocatedPrefix, countAfter, ite_eq_right live]
  · intro q
    rw [rep.index q]
    simp only [Getter.readIndex, ← indexSlot_eq, CoordinatorStorage.wordFrame (separate.indices q)]

/-- A retained logical root has the same physical lookup before and after the
    setter, including when the queried question acquires its first index. -/
theorem retainedRead {s t : State} {before : Storage} {effects : Effects} {base q query : Word}
    {root old : Root} {value : Nat} {next : Root} {outcome : Option Outcome}
    (valid : s.Valid) (pre : Readback.StorageRep s before base)
    (counters : CounterRep s before base) (step : SetNonzero s root.toNat q.toNat value t next.toNat)
    (writes : SetterEffects s t before effects base q)
    (oldValid : ValidInput s.tree old.toNat)
    (read : Reads s old.toNat query.toNat (storedWord outcome)) :
    Getter.runQuestion (applyEffects before effects) base query 257 old =
      Getter.runQuestion before base query 257 old := by
  have history : History s t := .snoc .refl step
  have afterValid := Composition.historyValidInput history valid oldValid
  obtain ⟨shape, represented, _⟩ := Readback.representedHeight oldValid
  have oldRead := Readback.physicalRead pre oldValid read
  obtain ⟨bound, reads⟩ := read
  have kept : Reads t old.toNat query.toNat (storedWord outcome) := by
    refine ⟨max bound shape.height, fun fuel enough => ?_⟩
    rw [(step.questionUpdate valid).2.2.2.2 _ _ represented fuel (by omega) query.toNat]
    exact reads fuel (by omega)
  exact (Readback.physicalRead (postRepresentation valid pre counters step writes).1
    afterValid kept).trans oldRead.symm

/-- Branch-pointer preservation additionally needs the setter and the child
    assignment to leave the retained branch word alone. -/
theorem retainedBranch {before : Storage} {effects : Effects}
    {child other : Universe} {next : Root}
    (setterFrame : effects (rootSlot other) = none)
    (assignmentFrame : rootSlot other ≠ rootSlot child) :
    readRoot (assignRoot (applyEffects before effects) child next) other =
      readRoot before other := by
  rw [CoordinatorStorage.branchFrame assignmentFrame]
  simp [readRoot, applyEffects, setterFrame]

/-- Supply the published Catalogue first-fix premise using storage effects and
    the selected child's slot separation. The successful call remains external. -/
theorem firstFix {s t : State} {before : Storage} {effects : Effects} {parent : Universe}
    {forkQuestion : Universe → Word} {proposal : Outcome} {next : Root}
    {set : Storage → Root → Word → Word → Option (Storage × Root)}
    (valid : s.Valid) (rootValid : ValidInput s.tree (readRoot before parent).toNat)
    (pre : CoordinatorStorage.StorageRep s before)
    (counters : CounterRep s before fixedTree)
    (miss : Reads s (readRoot before parent).toNat (forkQuestion parent).toNat (storedWord none))
    (step : SetNonzero s (readRoot before parent).toNat (forkQuestion parent).toNat
      (storedWord (some proposal)) t next.toNat)
    (writes : SetterEffects s t before effects fixedTree (forkQuestion parent))
    (success : set before (readRoot before parent) (forkQuestion parent) (encode (some proposal)) =
      some (applyEffects before effects, next))
    (separate : AssignmentSeparate t fixedTree (childKey parent (raw proposal))) :
    let root := readRoot before parent
    let child := childKey parent (raw proposal)
    let after := applyEffects before effects
    (∃ result, prepareTail (Readback.physicalMap fixedTree set) before
      (readRoot before) forkQuestion parent child (raw proposal) = some result ∧
      result.actions = [.get root (forkQuestion parent),
        .set root (forkQuestion parent) (encode (some proposal)), .assignFixedRoot child next] ∧
      result.store = after ∧ result.fixedRoots child = readRoot (assignRoot after child next) child) ∧
    publicRead (assignRoot after child next) child (forkQuestion parent) =
      some (Composition.publicValue (some proposal)) := by
  obtain ⟨post, postCounters⟩ := postRepresentation valid pre counters step writes
  exact Catalogue.firstFix valid rootValid pre miss step success
    (assignmentPreserves (root := next) post postCounters separate).1

#print axioms applyEffectsOf
#print axioms postRepresentation
#print axioms assignmentPreserves
#print axioms retainedRead
#print axioms retainedBranch
#print axioms firstFix

end Inv16FreshRoot.SetterStorage
