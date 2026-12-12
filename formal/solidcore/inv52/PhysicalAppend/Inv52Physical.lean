import Inv52Source
import Inv52PhysicalLayout

namespace Inv52.Physical
open SolidCore.Solidity.Source (State Value Word StorageLayout StorageMap
  mappingStorageSlot wordBitRange wordReplaceBitRange)
open SolidCore.Solidity.Shared (norm)

def counterCell (base : Word) : Word := norm (base + lastIdSlot)
def mappingCell (base : Word) : Word := norm (base + nodesSlot)
def nodeCell (base id offset : Word) : Word :=
  norm (mappingStorageSlot (mappingCell base) id + offset)

def count (memory : State) (base : Word) : Nat :=
  wordBitRange (lastIdOffset * 8) (lastIdBytes * 8) (memory.loadSlot (counterCell base))

def row (memory : State) (base id : Word) : Node :=
  let read := fun slot offset bytes =>
    wordBitRange (offset * 8) (bytes * 8) (memory.loadSlot (nodeCell base id slot))
  ⟨read timestampSlot timestampOffset timestampBytes, read sizeSlot sizeOffset sizeBytes,
    read leftSlot leftOffset leftBytes, read rightSlot rightOffset rightBytes,
    read nextSlot nextOffset nextBytes, read valueSlot valueOffset valueBytes⟩

def Represents (memory : State) (base : Word) (s : Store) : Prop :=
  count memory base = s.lastId ∧ ∀ i, i < 2^64 → row memory base i = s.nodes i

/-- Only the next write's footprint must be disjoint from the other represented
    cells. Addresses include hashing and modular slot addition. -/
structure Separated (base fresh : Word) : Prop where
  counter : ∀ i, i < 2^64 → ∀ k, k < 3 → nodeCell base i k ≠ counterCell base
  freshRow : ∀ i, i < 2^64 → i ≠ fresh → ∀ k, k < 3 → ∀ j, j < 3 →
    nodeCell base i k ≠ nodeCell base fresh j

def patch (memory : State) (cell offset bytes field : Word) : State :=
  memory.storeSlot cell (wordReplaceBitRange (offset * 8) (bytes * 8)
    (memory.loadSlot cell) field)

def writeCount (memory : State) (base id : Word) : State :=
  patch memory (counterCell base) lastIdOffset lastIdBytes id

def writeRowWith (memory : State) (cell : Word → Word) (n : Node) : State :=
  let write := fun memory slot offset bytes field =>
    patch memory (cell slot) offset bytes field
  let memory := write memory timestampSlot timestampOffset timestampBytes n.timestamp
  let memory := write memory sizeSlot sizeOffset sizeBytes n.size
  let memory := write memory leftSlot leftOffset leftBytes n.left
  let memory := write memory rightSlot rightOffset rightBytes n.right
  let memory := write memory nextSlot nextOffset nextBytes n.next
  memory.storeSlot (cell valueSlot) n.value

def writeRow (memory : State) (base id : Word) (n : Node) : State :=
  writeRowWith memory (nodeCell base id) n

def view (memory : State) (base : Word) : Store :=
  ⟨count memory base, fun i => if i < 2^64 then row memory base i else emptyNode⟩

/-- Simulates the writer from decoded input, including its guards and both
    checked size additions. The return pair is the new ID and written memory. -/
def execute (memory : State) (base head timestamp value : Word) : Option (Word × State) := do
  let s := view memory base
  let first := s.nodes head
  if value = 0 ∨ (head ≠ 0 ∧ timestamp ≤ first.timestamp) then none else
    let second := s.nodes first.next
    let join := first.next != 0 && first.size == second.size
    if join && decide (2^48 ≤ first.size + second.size) then none else
      let n : Node := if join then
        ⟨timestamp, 1 + (first.size + second.size), head, first.next, second.next, value⟩
      else ⟨timestamp, 1, 0, 0, head, value⟩
      let id := s.lastId + 1
      if 2^48 ≤ n.size ∨ 2^64 ≤ id then none else
        some (id, writeRow (writeCount memory base id) base id n)

/-- The independently evaluated physical writer takes exactly the same normal
    return path as the published model on the decoded store. -/
theorem execute_model (memory : State) (base head timestamp value : Word) :
    execute memory base head timestamp value =
      (append (view memory base) head timestamp value).map (fun _ =>
        let s := view memory base
        let id := s.lastId + 1
        (id, writeRow (writeCount memory base id) base id (newNode s head timestamp value))) := by
  simp only [execute, append, newNode, joins]
  -- Lean 4.36's `split` rejects these Bool/Prop conditionals; case on them explicitly.
  by_cases h1 : value = 0 ∨ head ≠ 0 ∧ timestamp ≤ ((view memory base).nodes head).timestamp
  · simp only [h1, ↓reduceIte, Option.map_none]
  · simp only [h1, ↓reduceIte]
    by_cases hj : (((view memory base).nodes head).next != 0 &&
      ((view memory base).nodes head).size ==
        ((view memory base).nodes ((view memory base).nodes head).next).size) = true <;>
      simp [hj, apply_ite (Option.map _)]

private theorem norm_norm (n : Nat) : norm (norm n) = norm n := Nat.mod_mod _ _

private theorem load_store (memory : State) (cell address value : Word) :
    (memory.storeSlot cell value).loadSlot address =
      if norm cell = norm address then norm value else memory.loadSlot address := by
  simp [State.storeSlot, State.loadSlot, StorageMap.lookup?, StorageMap.insertLoop,
    Std.HashMap.getElem?_insert]
  by_cases h : norm cell = norm address <;> simp [h]

private theorem nodeCell_distinct (base id k j : Nat) (hk : k < 3) (hj : j < 3)
    (hne : k ≠ j) : nodeCell base id k ≠ nodeCell base id j := by
  let hash := mappingStorageSlot (mappingCell base) id
  change (hash + k) % 2^256 ≠ (hash + j) % 2^256
  intro same
  have recover (n : Nat) (hn : n < 3) :
      ((hash + n) % 2^256 + (2^256 - hash % 2^256)) % 2^256 = n := by
    rw [Nat.add_mod hash n, Nat.mod_eq_of_lt (by omega : n < 2^256), Nat.mod_add_mod]
    have hb : hash % 2^256 < 2^256 := Nat.mod_lt _ (by decide)
    have hsum : hash % 2^256 + (2^256 - hash % 2^256) = 2^256 := by
      rw [Nat.add_comm, Nat.sub_add_cancel (Nat.le_of_lt hb)]
    rw [Nat.add_right_comm, hsum, Nat.add_mod_left, Nat.mod_eq_of_lt (by omega : n < 2^256)]
  exact hne ((recover k hk).symm.trans (same ▸ recover j hj))

private theorem patch_read (memory : State) (cell address offset bytes field : Word) :
    (patch memory cell offset bytes field).loadSlot address =
      if norm cell = norm address then
        wordReplaceBitRange (offset * 8) (bytes * 8) (memory.loadSlot cell) field
      else memory.loadSlot address := by
  rw [patch, load_store]
  unfold wordReplaceBitRange
  split
  · split <;> exact norm_norm _
  · rfl

theorem view_eq {memory base s} (h : Represents memory base s) (hv : Valid s) :
    view memory base = s := by
  rcases s with ⟨lastId, nodes⟩
  have hb : lastId < 2^64 := by
    have hc := h.1
    unfold count lastIdBytes lastIdOffset wordBitRange norm SolidCore.Solidity.Shared.wordModulus at hc
    simp at hc
    change (memory.loadSlot (counterCell base) % 2^256 % 2^64) % 2^256 = lastId at hc
    omega
  unfold view
  congr 1
  · exact h.1
  · funext i
    split
    · exact h.2 i ‹_›
    · exact (hv.fresh i (by change lastId < i; omega)).symm

private theorem norm_counter (base : Word) :
    norm (counterCell base) = counterCell base := norm_norm _

private theorem norm_node (base id k : Word) :
    norm (nodeCell base id k) = nodeCell base id k := norm_norm _

private theorem decode_counter (raw id : Nat) (hid : id < 2^64) :
    wordBitRange 0 64 (wordReplaceBitRange 0 64 raw id) = id := by
  simp [wordBitRange, wordReplaceBitRange, norm, SolidCore.Solidity.Shared.wordModulus,
    show EvmYul.UInt256.size = 2^256 from rfl, Nat.reducePow] at *
  change @Eq Nat _ _
  omega

private theorem row_decode (w0 w1 timestamp size left right next : Nat)
    (ht : timestamp < 2^48) (hs : size < 2^48) (hl : left < 2^64)
    (hr : right < 2^64) (hn : next < 2^64) :
    let a := wordReplaceBitRange 0 48 w0 timestamp
    let b := wordReplaceBitRange 48 48 a size
    let c := wordReplaceBitRange 96 64 b left
    let d := wordReplaceBitRange 160 64 c right
    let e := wordReplaceBitRange 0 64 w1 next
    wordBitRange 0 48 d = timestamp ∧ wordBitRange 48 48 d = size ∧
    wordBitRange 96 64 d = left ∧ wordBitRange 160 64 d = right ∧
    wordBitRange 0 64 e = next := by
  dsimp only
  refine ⟨?_, ?_, ?_, ?_, decode_counter w1 next hn⟩ <;>
    simp [wordBitRange, wordReplaceBitRange, norm, SolidCore.Solidity.Shared.wordModulus,
      show EvmYul.UInt256.size = 2^256 from rfl, Nat.reducePow] at * <;> change @Eq Nat _ _ <;> omega


private theorem writeRow_frame (memory : State) (base id address : Word)
    (apart : ∀ k, k < 3 → nodeCell base id k ≠ norm address) :
    (writeRow memory base id n).loadSlot address = memory.loadSlot address := by
  simp [writeRow, writeRowWith, timestampSlot, sizeSlot, leftSlot, rightSlot, nextSlot, valueSlot,
    load_store, patch_read, norm_node, apart 0 (by decide), apart 1 (by decide),
    apart 2 (by decide)]

private theorem writeRow_reads (memory : State) (base id : Word) (n : Node)
    (ht : n.timestamp < 2^48) (hs : n.size < 2^48) (hl : n.left < 2^64)
    (hr : n.right < 2^64) (hn : n.next < 2^64) (hv : n.value < 2^256) :
    row (writeRow memory base id n) base id = n := by
  have apart (k j : Nat) (hk : k < 3) (hj : j < 3) (hne : k ≠ j) :=
    nodeCell_distinct base id k j hk hj hne
  have ne01 := apart 0 1 (by decide) (by decide) (by decide)
  have ne02 := apart 0 2 (by decide) (by decide) (by decide)
  have ne10 := Ne.symm ne01
  have ne12 := apart 1 2 (by decide) (by decide) (by decide)
  have ne20 := Ne.symm ne02
  have ne21 := Ne.symm ne12
  obtain ⟨a, b, c, d, e⟩ := row_decode (memory.loadSlot (nodeCell base id 0))
    (memory.loadSlot (nodeCell base id 1)) n.timestamp n.size n.left n.right n.next
    ht hs hl hr hn
  have f : wordBitRange 0 256 (norm n.value) = n.value := by
    simpa [wordBitRange, norm, SolidCore.Solidity.Shared.wordModulus,
      show EvmYul.UInt256.size = 2^256 from rfl] using Nat.mod_eq_of_lt hv
  obtain ⟨timestamp, size, left, right, next, value⟩ := n
  simp [row, writeRow, writeRowWith, timestampSlot, timestampOffset, timestampBytes,
    sizeSlot, sizeOffset, sizeBytes, leftSlot, leftOffset, leftBytes,
    rightSlot, rightOffset, rightBytes, nextSlot, nextOffset, nextBytes,
    valueSlot, valueOffset, valueBytes, load_store, patch_read, norm_node,
    ne01, ne10, ne20, ne21, a, b, c, d, e, f]

theorem append_bounds {s t : Store} {head timestamp value : Nat}
    (h : append s head timestamp value = some t) :
    (newNode s head timestamp value).size < 2^48 ∧ s.lastId + 1 < 2^64 := by
  simp only [append] at h
  split at h
  · contradiction
  · split at h
    · contradiction
    · split at h
      · contradiction
      · rename_i hbounds
        exact ⟨Nat.lt_of_not_ge (fun hb => hbounds (Or.inl hb)),
          Nat.lt_of_not_ge (fun hb => hbounds (Or.inr hb))⟩

theorem written_represents {memory base s t head timestamp value}
    (rep : Represents memory base s) (valid : Valid s) (parent : head ≤ s.lastId)
    (ht : timestamp < 2^48) (hv : value < 2^256)
    (success : append s head timestamp value = some t)
    (apart : Separated base (s.lastId + 1)) :
    Represents (writeRow (writeCount memory base (s.lastId + 1)) base
      (s.lastId + 1) (newNode s head timestamp value)) base t := by
  let id := s.lastId + 1
  let mid := writeCount memory base id
  let n := newNode s head timestamp value
  obtain ⟨sizeBound, idBound⟩ := append_bounds success
  obtain ⟨hid, _, fresh, _, old⟩ := allocation valid success
  constructor
  · unfold count
    rw [writeRow_frame _ _ _ _ (by
      intro k hk
      rw [norm_counter]
      exact apart.counter id idBound k hk)]
    rw [hid]
    simpa [mid, id, writeCount, patch_read, norm_counter, lastIdOffset, lastIdBytes]
      using decode_counter (memory.loadSlot (counterCell base)) id idBound
  · intro i hi
    by_cases eq : i = id
    · subst i
      rw [hid] at fresh
      rw [fresh]
      obtain ⟨hl, hr, hn⟩ := newNode_links valid parent (timestamp := timestamp) (value := value)
      have time : n.timestamp = timestamp := by simp [n, newNode]; split <;> rfl
      exact writeRow_reads mid base id n (time ▸ ht) sizeBound
        (Nat.lt_trans hl idBound) (Nat.lt_trans hr idBound) (Nat.lt_trans hn idBound)
        (by simpa [n, newNode_value] using hv)
    · rw [old i (by rwa [hid])]
      have frame (k : Nat) (hk : k < 3) :
          (writeRow mid base id n).loadSlot (nodeCell base i k) =
            memory.loadSlot (nodeCell base i k) := by
        rw [writeRow_frame _ _ _ _ (by
          intro j hj
          rw [norm_node]
          exact Ne.symm (apart.freshRow i hi eq k hk j hj))]
        simp [mid, writeCount, patch_read, norm_counter, norm_node,
          Ne.symm (apart.counter i hi k hk)]
      rw [← rep.2 i hi]
      simp [row, timestampSlot, sizeSlot, leftSlot, rightSlot, nextSlot, valueSlot,
        frame 0 (by decide), frame 1 (by decide), frame 2 (by decide), id, mid, n]

/-- Every successful logical append from represented memory constructs its own
    physical post-state, with the exact successor, allocated row and query frame. -/
theorem append_frame {memory base s t head timestamp value}
    (rep : Represents memory base s) (valid : Valid s) (parent : head ≤ s.lastId)
    (ht : timestamp < 2^48) (hv : value < 2^256)
    (success : append s head timestamp value = some t)
    (apart : Separated base (s.lastId + 1)) :
    ∃ after, execute memory base head timestamp value = some (s.lastId + 1, after) ∧
      Represents after base t ∧ count after base = s.lastId + 1 ∧
      row memory base (s.lastId + 1) = emptyNode ∧
      row after base (s.lastId + 1) = newNode s head timestamp value ∧
      (∀ old deadline, old ≤ s.lastId →
        ceiling (view after base) old deadline = ceiling (view memory base) old deadline) ∧
      (∀ address, norm address ≠ counterCell base →
        (∀ k, k < 3 → norm address ≠ nodeCell base (s.lastId + 1) k) →
        after.loadSlot address = memory.loadSlot address) := by
  obtain ⟨hid, empty, new, _, _⟩ := allocation valid success
  have hb := (append_bounds success).2
  rw [hid] at empty new
  have post := written_represents rep valid parent ht hv success apart
  refine ⟨_, ?_, post, post.1.trans hid, (rep.2 _ hb).trans empty,
    (post.2 _ hb).trans new, ?_, ?_⟩
  · rw [execute_model, view_eq rep valid, success]
    rfl
  · intro old deadline ho
    rw [view_eq rep valid, view_eq post (append_valid valid parent success)]
    exact append_preserves_ceiling valid success ho
  · intro address hc hn
    rw [writeRow_frame _ _ _ _ (fun k hk => Ne.symm (hn k hk))]
    simp [writeCount, patch_read, norm_counter, Ne.symm hc]

#print axioms execute_model
#print axioms append_frame
end Inv52.Physical
