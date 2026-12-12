import PackedFloor
import Inv52Source
import Inv41BoundLayout

namespace Inv41.BoundReads

open Inv16FreshRoot.Getter

def readFrozenRow (storage : Storage) (base : Word) (id : Root) : Inv52.Node :=
  let slot := mappingSlot (id.zeroExtend 256) (base + Layout.nodesSlot)
  ⟨(field 48 (storage (slot + Layout.timestampSlot)) Layout.timestampByte).toNat,
    (field 48 (storage (slot + Layout.sizeSlot)) Layout.sizeByte).toNat,
    (field 64 (storage (slot + Layout.leftSlot)) Layout.leftByte).toNat,
    (field 64 (storage (slot + Layout.rightSlot)) Layout.rightByte).toNat,
    (field 64 (storage (slot + Layout.nextSlot)) Layout.nextByte).toNat,
    (storage (slot + Layout.valueSlot)).toNat⟩

def frozenCounter (storage : Storage) (base : Word) : Nat :=
  (field 64 (storage (base + Layout.lastIdSlot)) Layout.lastIdByte).toNat

/-- Raw reads, with Solidity's uint64 mapping key. Traversal only accesses
    IDs in the represented prefix. -/
def decodeFrozen (storage : Storage) (base : Word) : Inv52.Store :=
  ⟨frozenCounter storage base, fun id => readFrozenRow storage base (BitVec.ofNat 64 id)⟩

structure FrozenStorageRep (store : Inv52.Store) (storage : Storage) (base : Word) : Prop where
  counter : frozenCounter storage base = store.lastId
  rows : ∀ i, i ≤ store.lastId → (decodeFrozen storage base).nodes i = store.nodes i

def arrayRoot (storage : Storage) (slot index : Word) : Root :=
  let start := BitVec.ofNat 256 <| SolidCore.Solidity.Source.Keccak.wordFromBytesBE <|
    SolidCore.Solidity.Source.Keccak.keccak256Bytes (wordBytes slot)
  field 64 (storage (start + BitVec.ofNat 256 (index.toNat / 4))) (8 * (index.toNat % 4))

/-- Source-level normal return, expressed as the unsigned uint256 result.
    The out-of-bounds case has no normal return. The published INV-52
    semantics runs the early exit, next-link loop and right-first child loop. -/
def publicCeiling (storage : Storage) (index : Word) (probe : BitVec 48) : Option Nat :=
  if index.toNat < (storage Layout.frozenRootsSlot).toNat then
    Inv52.ceiling (decodeFrozen storage Layout.frozenHistorySlot)
      (arrayRoot storage Layout.frozenRootsSlot index).toNat probe.toNat
  else none

def publicFloor (storage : Storage) (index : Word) (probe : BitVec 48) (fuel : Nat) :
    Option Word :=
  if index.toNat < (storage Layout.rootsSlot).toNat then
    FloorRead.runFloor storage Layout.treeSlot (probe.zeroExtend 256) fuel
      (arrayRoot storage Layout.rootsSlot index)
  else none

/-- Ordered selection carries the complete packed row's checkpoint on the
    successful path, before its payload is projected out for the return. -/
def PackedSelection (store : Inv52.Store) (head probe : Nat) : Option Entry → Prop
  | none => Inv52.eligible store probe head = false
  | some e => SelectedRow store head probe e

private theorem packed_ceiling {store : Inv52.Store} {storage : Storage} {base : Word}
    {head probe : Nat} {history : List Entry}
    (packed : FrozenStorageRep store storage base) (valid : Inv52.Valid store)
    (allocated : head ≤ store.lastId) (forest : Forest store head history) :
    ∃ answer, Ceiling probe history answer ∧
      Inv52.ceiling (decodeFrozen storage base) head probe = some (word answer) ∧
      PackedSelection (decodeFrozen storage base) head probe answer := by
  let raw := decodeFrozen storage base
  have guard (id : Nat) (bound : id ≤ store.lastId) :
      Inv52.eligible raw probe id = Inv52.eligible store probe id := by
    simp [Inv52.eligible, packed.rows id bound, raw]
  have next (id : Nat) (pos : 0 < id) (bound : id ≤ store.lastId) :
      Inv52.nextRoot raw probe id = Inv52.nextRoot store probe id := by
    have link := (valid.allocated id pos bound).2.2.2
    simpa only [Inv52.nextRoot, show raw.nodes id = store.nodes id from packed.rows id bound] using
      congrArg (fun ok => if ok then some (store.nodes id).next else none)
        (guard (store.nodes id).next (by omega))
  have child (id : Nat) (pos : 0 < id) (bound : id ≤ store.lastId) :
      Inv52.nextChild raw probe id = Inv52.nextChild store probe id := by
    have ⟨left, right, _⟩ := (valid.allocated id pos bound).2
    simp only [Inv52.nextChild, show raw.nodes id = store.nodes id from packed.rows id bound,
      guard _ (show (store.nodes id).right ≤ store.lastId by omega),
      guard _ (show (store.nodes id).left ≤ store.lastId by omega)]
  cases ok : Inv52.eligible store probe head with
  | false =>
    have rawMiss := (guard head allocated).trans ok
    refine ⟨none, forest.miss ok, ?_, rawMiss⟩
    change Inv52.ceiling raw head probe = _
    simp [Inv52.ceiling, rawMiss, word]
  | true =>
    have pos := Inv52.eligible_pos ok
    have rawHit := (guard head allocated).trans ok
    have rootDec := Inv52.root_decreases valid probe
    have childDec := Inv52.child_decreases valid probe
    obtain ⟨top, topWalk, topPos, topBound⟩ := Inv52.walk_total rootDec pos allocated (Nat.le_refl _)
    obtain ⟨found, foundWalk, _, foundBound⟩ :=
      Inv52.walk_total childDec topPos (Nat.le_trans topBound allocated) topBound
    obtain ⟨canonicalTop, canonicalFound, topPath, foundPath, best⟩ := forest.select ok
    have topEq := Inv52.finishes_unique topPath (Inv52.walk_finishes topWalk)
    subst canonicalTop
    have foundEq := Inv52.finishes_unique foundPath (Inv52.walk_finishes foundWalk)
    subst canonicalFound
    have rawTop := (Inv52.walk_frame rootDec next pos allocated).trans topWalk
    have rawFound :=
      (Inv52.walk_frame childDec child topPos (Nat.le_trans topBound allocated)).trans foundWalk
    have row : raw.nodes found = store.nodes found := packed.rows found (by omega)
    refine ⟨some (entry store found), best, ?_, rawHit, top, found,
      Inv52.walk_finishes rawTop, Inv52.walk_finishes rawFound, ?_⟩
    · change Inv52.ceiling raw head probe = _
      simp [Inv52.ceiling, rawHit, rawTop, rawFound, word, entry, row]
    · change entry raw found = _
      simp [entry, row]

theorem public_ceiling {store : Inv52.Store} {storage : Storage} {index : Word}
    {probe : BitVec 48} {history : List Entry}
    (inBounds : index.toNat < (storage Layout.frozenRootsSlot).toNat)
    (packed : FrozenStorageRep store storage Layout.frozenHistorySlot) (valid : Inv52.Valid store)
    (allocated : (arrayRoot storage Layout.frozenRootsSlot index).toNat ≤ store.lastId)
    (forest : Forest store (arrayRoot storage Layout.frozenRootsSlot index).toNat history) :
    ∃ answer, Ceiling probe.toNat history answer ∧
      publicCeiling storage index probe = some (word answer) ∧
      PackedSelection (decodeFrozen storage Layout.frozenHistorySlot)
        (arrayRoot storage Layout.frozenRootsSlot index).toNat probe.toNat answer := by
  simpa only [publicCeiling, inBounds, ite_true] using
    packed_ceiling packed valid allocated forest (probe := probe.toNat)

structure PublicSnapshot (stores : WriterStores) (storage : Storage)
    (floorIndex ceilingIndex : Word) (shape : Option Patricia) (history : List Entry) : Prop where
  floorInBounds : floorIndex.toNat < (storage Layout.rootsSlot).toNat
  ceilingInBounds : ceilingIndex.toNat < (storage Layout.frozenRootsSlot).toNat
  floorRows : TreeStorageRep stores.patricia storage Layout.treeSlot
  ceilingRows : FrozenStorageRep stores.frozen storage Layout.frozenHistorySlot
  frozenValid : Inv52.Valid stores.frozen
  retained : Retained stores (arrayRoot storage Layout.rootsSlot floorIndex).toNat
    (arrayRoot storage Layout.frozenRootsSlot ceilingIndex).toNat shape history

private theorem zero_iff_absent {eligible better history answer}
    (best : Best eligible better history answer) (nonzero : ∀ e ∈ history, e.value ≠ 0) :
    word answer = 0 ↔ ∀ e ∈ history, ¬ eligible e.stamp := by
  cases answer with
  | none => exact ⟨fun _ => best, fun _ => rfl⟩
  | some e =>
    exact ⟨fun zero => False.elim (nonzero e best.1 zero),
      fun absent => False.elim (absent e best.1 best.2.1)⟩

theorem public_bounds {stores storage floorIndex ceilingIndex shape history}
    (snapshot : PublicSnapshot stores storage floorIndex ceilingIndex shape history)
    (probe : BitVec 48) (fuel : Nat) (enough : (shape.map FloorRead.depth).getD 0 ≤ fuel) :
    let lower := shape.bind (Patricia.floor probe.toNat)
    ∃ upper, Floor probe.toNat history lower ∧ Ceiling probe.toNat history upper ∧
      publicFloor storage floorIndex probe fuel = some (BitVec.ofNat 256 (word lower)) ∧
      publicCeiling storage ceilingIndex probe = some (word upper) ∧
      PackedFloorSelection storage Layout.treeSlot (probe.zeroExtend 256) fuel
        (arrayRoot storage Layout.rootsSlot floorIndex) lower ∧
      PackedSelection (decodeFrozen storage Layout.frozenHistorySlot)
        (arrayRoot storage Layout.frozenRootsSlot ceilingIndex).toNat probe.toNat upper ∧
      ((publicFloor storage floorIndex probe fuel).map BitVec.toNat = some 0 ↔
        ∀ e ∈ history, probe.toNat < e.stamp) ∧
      (publicCeiling storage ceilingIndex probe = some 0 ↔ ∀ e ∈ history, e.stamp < probe.toNat) := by
  obtain ⟨_, floorBest, _, _, _⟩ := lookup_bounds snapshot.retained.agrees probe.toNat
  obtain ⟨upper, ceilBest, ceilRun, selected⟩ := public_ceiling (probe := probe)
    snapshot.ceilingInBounds snapshot.ceilingRows snapshot.frozenValid snapshot.retained.allocated
    snapshot.retained.agrees.forest
  let root := arrayRoot storage Layout.rootsSlot floorIndex
  have floorSelected := packed_floor_selection (root := root) (key := probe.zeroExtend 256)
    snapshot.floorRows snapshot.retained.reads snapshot.retained.agrees.patricia
    (fun e mem => snapshot.retained.agrees.nonzero e ((snapshot.retained.agrees.common e).mp mem))
    fuel enough
  rw [BitVec.zeroExtend_eq_setWidth, BitVec.toNat_setWidth_of_le (by decide : 48 ≤ 256)] at floorSelected
  have projection := floorLeaf_value storage Layout.treeSlot (probe.zeroExtend 256) fuel root
  have reads : let lower := shape.bind (Patricia.floor probe.toNat)
      publicFloor storage floorIndex probe fuel = some (BitVec.ofNat 256 (word lower)) ∧
      (publicFloor storage floorIndex probe fuel).map BitVec.toNat = some (word lower) := by
    change publicFloor storage floorIndex probe fuel = _ ∧
      (publicFloor storage floorIndex probe fuel).map BitVec.toNat = _
    unfold publicFloor
    rw [ite_eq_left snapshot.floorInBounds, ← show root = arrayRoot storage Layout.rootsSlot floorIndex from rfl,
      ← projection]
    cases lower : shape.bind (Patricia.floor probe.toNat) with
    | none =>
      rw [lower] at floorSelected
      change floorLeaf storage Layout.treeSlot (probe.zeroExtend 256) fuel root = some none at floorSelected
      rw [floorSelected]
      exact ⟨rfl, rfl⟩
    | some e =>
      rw [lower] at floorSelected
      obtain ⟨id, run, _, same⟩ := floorSelected
      have payload := congrArg Entry.value same
      change (readRow storage Layout.treeSlot id).value.toNat = e.value at payload
      rw [run]
      simp only [Option.map_some, Option.getD_some, word]
      refine ⟨congrArg some (BitVec.eq_of_toNat_eq ?_), congrArg some payload⟩
      rw [BitVec.toNat_ofNat, ← payload, Nat.mod_eq_of_lt (readRow storage Layout.treeSlot id).value.isLt]
  refine ⟨upper, floorBest, ceilBest, reads.1, ceilRun, floorSelected, selected, ?_, ?_⟩
  · simpa only [reads.2, Option.some.injEq, Nat.not_le] using
      zero_iff_absent floorBest snapshot.retained.agrees.nonzero
  · simpa only [ceilRun, Option.some.injEq, Nat.not_le] using
      zero_iff_absent ceilBest snapshot.retained.agrees.nonzero

theorem public_exact_record {stores storage floorIndex ceilingIndex shape history}
    (snapshot : PublicSnapshot stores storage floorIndex ceilingIndex shape history)
    (probe : BitVec 48) (fuel : Nat) (enough : (shape.map FloorRead.depth).getD 0 ≤ fuel)
    {e : Entry} (mem : e ∈ history) (stamp : e.stamp = probe.toNat) :
    shape.bind (Patricia.floor probe.toNat) = some e ∧
      PackedFloorSelection storage Layout.treeSlot (probe.zeroExtend 256) fuel
        (arrayRoot storage Layout.rootsSlot floorIndex) (some e) ∧
      SelectedRow (decodeFrozen storage Layout.frozenHistorySlot)
        (arrayRoot storage Layout.frozenRootsSlot ceilingIndex).toNat probe.toNat e ∧
      publicFloor storage floorIndex probe fuel = some (BitVec.ofNat 256 e.value) ∧
      publicCeiling storage ceilingIndex probe = some e.value := by
  obtain ⟨upper, fl, cl, floorRun, ceilRun, floorSelected, selected, _, _⟩ :=
    public_bounds snapshot probe fuel enough
  have le : e.stamp ≤ probe.toNat := by omega
  have ge : probe.toNat ≤ e.stamp := by omega
  have lo := floor_at fl mem le (fun _ _ h => by omega) snapshot.retained.agrees.unique
  have hi := ceiling_at cl mem ge (fun _ _ h => by omega) snapshot.retained.agrees.unique
  rw [lo] at floorRun floorSelected
  rw [hi] at ceilRun selected
  exact ⟨lo, floorSelected, selected, floorRun, ceilRun⟩

#print axioms public_ceiling
#print axioms public_bounds
#print axioms public_exact_record

end Inv41.BoundReads
