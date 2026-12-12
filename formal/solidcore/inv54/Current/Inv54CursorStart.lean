import Inv54PreClaims
import Inv21History

set_option autoImplicit false

namespace Inv54.Current
open Inv51 Inv54.Eligibility

/-- The cursor's raw offset is the same prefix used by the refund and fill reads. -/
private theorem locate_prefix (target : Entry) (tree : Tree) (start : Nat) :
    (bidPrefix target (encode tree)).map (start + ·) =
      (Inv21.locate target tree start).map Inv21.Slot.start := by
  induction tree generalizing start with
  | empty => rfl
  | node id price lots left right hl hr =>
    simp only [encode, Stored.refresh, bidPrefix, Inv21.locate,
      (encoded_metadata left).2.2]
    by_cases same : target.1 = id
    · simp [same]
    · simp only [same, Ne.symm same, ite_false]
      split
      · exact hl start
      · change _ = (Inv21.locate target right (start + left.weight + lots)).map Inv21.Slot.start
        rw [← hr (start + left.weight + lots)]
        simp [Option.map_map, Function.comp_def, Nat.add_assoc]

/-- A registered cursor slot's raw start equals its price/time rank. -/
theorem cursor_start_rank {tree : Tree} {slot : Inv21.Slot}
    (ordered : tree.ordered) (unique : (tree.entries.map Prod.fst).Nodup)
    (member : slot ∈ Inv21.slots tree 0) :
    slot.start = rank slot.entry tree.entries := by
  have entry : slot.entry ∈ tree.entries :=
    Inv21.slots_entries tree 0 ▸ List.mem_map_of_mem member
  have prefixRead := locate_prefix slot.entry tree 0
  rw [model_rank tree slot.entry entry ordered unique,
    Inv21.locate_correct ordered member unique] at prefixRead
  simpa using (Option.some.inj prefixRead).symm

/-- The common premise in INV-21's empty-claim updates, with the cursor's actual
    clipped fill rather than an assumed equality to the refund allocation. -/
theorem preclaimed_cursor_zero {terms : Terms} {s t : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) (later : History terms s t)
    {slot : Inv21.Slot} (member : slot ∈ Inv21.slots t.book.root.erase 0)
    (marked : claimed slot.entry.1 = true)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    slot.fill (closeCount t.book.root cap terms.inventory floor) = 0 := by
  have facts := ((preclaim_provenance run).1.append later).reached
  obtain ⟨_, tree, root, _, ordered, _, unique, _, _⟩ := facts.tree
  have decoded : t.book.root.erase = tree := by rw [root, (encoded_metadata tree).1]
  have prefixRead := cursor_start_rank (decoded ▸ ordered) (decoded ▸ unique) member
  have entry : slot.entry ∈ t.entries := by
    change slot.entry ∈ t.book.root.erase.entries
    exact Inv21.slots_entries t.book.root.erase 0 ▸ List.mem_map_of_mem member
  obtain ⟨bid, read, minimum, lots⟩ := (facts.rows _ _ _).mp entry
  have zero := preclaimed_zero run later read marked cap floor within
  have same : bid.entry slot.entry.1 = slot.entry := by
    simp only [Bid.entry, minimum, lots]
  simpa [Inv21.Slot.fill, Inv21.fill, Inv21.Slot.stop, prefixRead,
    allocation, closeFill, same, OpenBook.entries] using zero

private def restoreClaims (settled : Nat → Bool) : List Inv21.Slot → Inv21.Snapshot
  | [] => Inv21.Snapshot.initial settled
  | slot :: rest => (restoreClaims settled rest).claimEmpty slot

private theorem restore_flags (settled : Nat → Bool) (slots : List Inv21.Slot) (key : Nat) :
    (restoreClaims settled slots).flags.feesRemoved key =
      decide (key ∈ slots.map (fun slot => slot.entry.1)) := by
  induction slots with
  | nil => rfl
  | cons slot rest ih =>
    by_cases same : key = slot.entry.1
    · simp [restoreClaims, Inv21.Snapshot.claimEmpty, Inv21.detach, same]
    · simp [restoreClaims, Inv21.Snapshot.claimEmpty, Inv21.detach, same, ih]

private theorem restore_updates (tree : Tree) (cap : Nat) (settled : Nat → Bool)
    (slots : List Inv21.Slot) (registered : ∀ slot ∈ slots, slot ∈ Inv21.slots tree 0)
    (unique : (slots.map (fun slot => slot.entry.1)).Nodup)
    (zero : ∀ slot ∈ slots, slot.fill cap = 0) :
    Inv21.Updates tree cap (Inv21.Snapshot.initial settled) (restoreClaims settled slots) := by
  induction slots with
  | nil => exact .nil _
  | cons slot rest ih =>
    have distinct := List.nodup_cons.mp unique
    refine .snoc (ih (fun s hs => registered s (by simp [hs])) distinct.2
      (fun s hs => zero s (by simp [hs]))) (.claimEmpty _ slot
        (registered slot (by simp)) (zero slot (by simp)) ?_)
    rw [restore_flags]
    simp [distinct.1]

/-- Construct the cursor's initial updates from the actual claimed flags at close.
    This supplies `History.beforeFirst` without postulating empty preclaims. -/
theorem preclaimed_cursor_start {terms : Terms} {s t : OpenBook} {claimed : Nat → Bool}
    (run : BeforeFinalization terms s claimed) (later : History terms s t)
    (cap floor : Nat) (within : cap ≤ terms.originalCap) :
    ∃ state : Inv21.Snapshot,
      Inv21.Updates t.book.root.erase (closeCount t.book.root cap terms.inventory floor)
        (Inv21.Snapshot.initial t.settled) state ∧
      (∀ key, state.flags.feesRemoved key = claimed key) ∧
      (∀ key, state.cache key = 0) := by
  let selected := (Inv21.slots t.book.root.erase 0).filter (fun slot => claimed slot.entry.1)
  have facts := ((preclaim_provenance run).1.append later).reached
  obtain ⟨_, tree, root, _, _, _, unique, _, _⟩ := facts.tree
  have decoded : t.book.root.erase = tree := by rw [root, (encoded_metadata tree).1]
  have slotUnique : ((Inv21.slots t.book.root.erase 0).map (fun slot => slot.entry.1)).Nodup := by
    have mapped : (((Inv21.slots t.book.root.erase 0).map Inv21.Slot.entry).map Prod.fst).Nodup := by
      rw [Inv21.slots_entries, decoded]
      exact unique
    simpa [List.map_map, Function.comp_def] using mapped
  have selectedUnique : (selected.map (fun slot => slot.entry.1)).Nodup :=
    slotUnique.sublist ((List.filter_sublist).map _)
  refine ⟨restoreClaims t.settled selected,
    restore_updates _ _ _ selected (fun _ h => (List.mem_filter.mp h).1) selectedUnique
      (fun slot h => preclaimed_cursor_zero run later (List.mem_filter.mp h).1
        (List.mem_filter.mp h).2 cap floor within), ?_, ?_⟩
  · intro key
    rw [restore_flags]
    apply Bool.eq_iff_iff.mpr
    simp only [decide_eq_true_eq]
    constructor
    · intro member
      obtain ⟨slot, registered, same⟩ := List.mem_map.mp member
      exact same ▸ (List.mem_filter.mp registered).2
    · intro marked
      obtain ⟨cut, bid, amount, history, read, _, _, _, _, tail⟩ :=
        ((preclaim_provenance run).2 key (Or.inr marked)).extend later
      have finalRead := ((tail.facts history.reached).2 key bid read).1
      have member := (facts.rows key bid.minimum bid.lots).mpr ⟨bid, finalRead, rfl, rfl⟩
      change (key, bid.minimum, bid.lots) ∈ t.book.root.erase.entries at member
      rw [← Inv21.slots_entries t.book.root.erase 0] at member
      obtain ⟨slot, registered, same⟩ := List.mem_map.mp member
      apply List.mem_map.mpr
      refine ⟨slot, List.mem_filter.mpr ⟨registered, ?_⟩, ?_⟩
      · simpa [same] using marked
      · exact congrArg Prod.fst same
  · intro key
    have cacheZero (slots : List Inv21.Slot) : (restoreClaims t.settled slots).cache key = 0 := by
      induction slots with
      | nil => rfl
      | cons slot rest ih => exact ih
    exact cacheZero selected

end Inv54.Current

#print axioms Inv54.Current.cursor_start_rank
#print axioms Inv54.Current.preclaimed_cursor_zero

#print axioms Inv54.Current.preclaimed_cursor_start
