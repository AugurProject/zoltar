import Inv41StorageRoot

namespace Inv41

open Inv16FreshRoot

/-- Zero is reserved for absent point reads throughout allocated leaf rows. -/
structure PatriciaStoreValid (s : DecodedStore) : Prop where
  keyWidth : ∀ id, (s.nodes id).key < 2^256
  leafValue : ∀ id k v, allocatedPrefix s id = some (.leaf k v) → v ≠ 0

private theorem allocate_nonzero {s t : DecodedStore} {id : Nat} {row : StorageNode}
    (prior : PatriciaStoreValid s)
    (fresh : ∀ k v, row.decode = .leaf k v → v ≠ 0)
    (width : row.key < 2^256)
    (alloc : allocate s row = some (id, t)) : PatriciaStoreValid t := by
  by_cases room : s.lastId + 1 < 2 ^ 64
  · simp only [allocate, checkedIncrement, ite_eq_left room] at alloc
    obtain ⟨rfl, rfl⟩ := alloc
    constructor
    · intro i
      by_cases same : i = s.lastId + 1
      · simpa only [ite_eq_left same] using width
      · simpa only [ite_eq_right same] using prior.keyWidth i
    intro i k v hd
    by_cases same : i = s.lastId + 1
    · subst i
      exact fresh k v (by simpa [allocatedPrefix] using hd)
    · by_cases live : 0 < i ∧ i ≤ s.lastId
      · exact prior.leafValue i k v (by
          have next : 0 < i ∧ i ≤ s.lastId + 1 := ⟨live.1, by omega⟩
          simpa [allocatedPrefix, live, next, same] using hd)
      · have dead : ¬ (0 < i ∧ i ≤ s.lastId + 1) := by omega
        simp [allocatedPrefix, dead] at hd
  · simp only [allocate, checkedIncrement, ite_eq_right room] at alloc
    contradiction

private theorem join_nonzero {s t : DecodedStore} {l r id : Nat}
    (prior : PatriciaStoreValid s) (join : joinUpdate s l r = some (id, t)) :
    PatriciaStoreValid t := by
  by_cases lz : l = 0
  · simp [joinUpdate, lz] at join
    exact join.2 ▸ prior
  by_cases rz : r = 0
  · simp [joinUpdate, lz, rz] at join
    exact join.2 ▸ prior
  simp only [joinUpdate, lz, rz, ite_false] at join
  refine allocate_nonzero prior ?_ (by exact prior.keyWidth l) join
  intro k v h
  simp only [StorageNode.decode] at h
  split at h
  · cases h
    have xorWidth := Nat.xor_lt_two_pow (prior.keyWidth l) (prior.keyWidth r)
    have hlog : ((s.nodes l).key ^^^ (s.nodes r).key).log2 + 1 < 2^16 := by
      by_cases z : (s.nodes l).key ^^^ (s.nodes r).key = 0
      · simp [z]
      · have lt := (Nat.log2_lt z).mpr xorWidth
        omega
    rename_i zero
    rw [Nat.mod_eq_of_lt hlog] at zero
    omega
  · contradiction

private theorem seed_nonzero {s t : DecodedStore} {old key value id : Nat}
    (prior : PatriciaStoreValid s) (width : key < 2^256) (nz : value ≠ 0)
    (seed : insertAtStop s old key value = some (id, t)) :
    PatriciaStoreValid t := by
  cases leaf : leafUpdate s key value with
  | none => simp [insertAtStop, leaf] at seed
  | some result =>
    obtain ⟨fresh, middle⟩ := result
    have afterLeaf := allocate_nonzero prior (fun k v rd => by
      simp [StorageNode.decode] at rd
      exact rd.2 ▸ nz) width leaf
    simp only [insertAtStop, leaf, bind, Option.bind, pure] at seed
    split at seed
    · cases seed
      exact afterLeaf
    · split at seed <;> exact join_nonzero afterLeaf seed

private theorem pops_nonzero {key path} {start : Nat × DecodedStore} {new t}
    (prior : PatriciaStoreValid start.2)
    (success : runPops key path start = some (new, t)) :
    PatriciaStoreValid t := by
  induction path generalizing start with
  | nil => cases success; exact prior
  | cons parent tail ih =>
    cases pop : popParent key parent start with
    | none => simp [runPops, pop] at success
    | some next =>
      apply ih (start := next) _ (by simpa [runPops, pop] using success)
      simp only [popParent, rebuildAncestor] at pop
      split at pop <;> exact join_nonzero prior pop

theorem StorageRoot.nonzero {s id root} (reads : StorageRoot s id root)
    (nz : PatriciaStoreValid s) : ∀ e ∈ floorEntries root, e.value ≠ 0 := by
  cases root with
  | none => simp [floorEntries]
  | some tree =>
    change Unfolds (allocatedPrefix s) id tree at reads
    induction reads with
    | leaf _ rd =>
      intro e mem
      simp [floorEntries, Patricia.entries] at mem
      subst e
      exact nz.leafValue _ _ _ rd
    | branch _ _ _ _ il ir =>
      intro e mem
      exact (List.mem_append.mp mem).elim (ir e) (il e)

/-- Successful nonzero branch of the Patricia writer, from descent through all
    reverse pops. The storage effects and lookup update follow from INV-16. -/
structure PatriciaWrite (s t : DecodedStore) (old new : Nat) (e : Entry) : Prop where
  reached : ∃ stop path seedRoot seedStore,
    Descent s e.stamp old path stop ∧
    insertAtStop s stop e.stamp e.value = some (seedRoot, seedStore) ∧
    runPops e.stamp path.reverse (seedRoot, seedStore) = some (new, t)

theorem PatriciaWrite.preserves {s t old new e}
    (write : PatriciaWrite s t old new e)
    (valid : ValidInput s old) (width : e.stamp < 2^256) (nz : e.value ≠ 0)
    (leaves : PatriciaStoreValid s) :
    RowsExtend s t ∧ ValidInput t new ∧ PatriciaStoreValid t ∧
    ∃ bound, ∀ fuel, bound ≤ fuel →
      lookup (allocatedPrefix t) e.stamp fuel new = some e.value ∧
      ∀ key, key ≠ e.stamp → lookup (allocatedPrefix t) key fuel new =
        lookup (allocatedPrefix s) key fuel old := by
  obtain ⟨_, _, _, _, descent, seed, pops⟩ := write.reached
  obtain ⟨_, _, frame, _, good, points⟩ := successfulInsertionTree valid width nz descent seed pops
  exact ⟨frame, good, pops_nonzero (seed_nonzero leaves width nz seed) pops, points⟩

end Inv41
