import Inv41PatriciaWrite
import Inv41FrozenWrite

namespace Inv41

open Inv16FreshRoot

structure WriterStores where
  patricia : DecodedStore
  frozen : Inv52.Store

structure WriterStores.Valid (s : WriterStores) : Prop where
  patricia : PatriciaStoreValid s.patricia
  frozen : Inv52.Valid s.frozen

/-- A retained snapshot couples two numeric roots to a single history. Its
    store can contain allocations made by other snapshots. -/
structure Retained (s : WriterStores) (id head : Nat) (root : Option Patricia)
    (history : List Entry) : Prop where
  reads : StorageRoot s.patricia id root
  input : ValidInput s.patricia id
  allocated : head ≤ s.frozen.lastId
  agrees : SameHistory root s.frozen head history

def WriterStores.empty : WriterStores :=
  ⟨⟨0, fun _ => ⟨0, 0, 0, 0, 0⟩⟩, Inv52.empty⟩

theorem empty_snapshot :
    WriterStores.Valid WriterStores.empty ∧ Retained WriterStores.empty 0 0 none [] := by
  refine ⟨⟨⟨fun _ => by change 0 < 2^256; decide, ?_⟩, Inv52.empty_valid⟩, ?_⟩
  · intro id k v read
    have dead : ¬ (0 < id ∧ id ≤ WriterStores.empty.patricia.lastId) := by
      change ¬ (0 < id ∧ id ≤ 0)
      omega
    simp [allocatedPrefix, dead] at read
  · exact ⟨rfl, Or.inl rfl, Nat.le_refl _, trivial, .empty, fun _ => Iff.rfl,
      by simp [UniqueStamps], by simp⟩

structure TimestampWrite (s t : WriterStores) (id head new : Nat) (e : Entry) : Prop where
  timestampWidth : e.stamp < 2^48
  patricia : PatriciaWrite s.patricia t.patricia id new e
  frozen : Inv52.append s.frozen head e.stamp e.value = some t.frozen

structure WriterStores.Extends (s t : WriterStores) : Prop where
  patricia : RowsExtend s.patricia t.patricia
  frozen : FrozenExtends s.frozen t.frozen

private theorem valid_input_frame {s t : DecodedStore} {id : Nat} (ext : RowsExtend s t)
    (valid : ValidInput s id) : ValidInput t id := by
  rcases valid with zero | ⟨rep, bit, valid⟩
  · exact Or.inl zero
  · refine Or.inr ⟨rep, bit, ?_⟩
    induction valid with
    | leaf nz read width => exact .leaf nz (rows_frame ext _ _ read) width
    | branch nz read _ _ lb rb lbit rbit sharedPrefix width il ir =>
      exact .branch nz (rows_frame ext _ _ read) il ir lb rb lbit rbit sharedPrefix width

theorem Retained.frame {s t id head root history}
    (prior : Retained s id head root history) (valid : WriterStores.Valid s)
    (ext : WriterStores.Extends s t) : Retained t id head root history :=
  ⟨prior.reads.frame ext.patricia, valid_input_frame ext.patricia prior.input,
    Nat.le_trans prior.allocated ext.frozen.1,
    { prior.agrees with forest := prior.agrees.forest.frame valid.frozen prior.allocated ext.frozen }⟩

private theorem unique_append {history : List Entry} {e : Entry}
    (old : UniqueStamps history) (newer : Older history [e]) :
    UniqueStamps (history ++ [e]) := by
  intro a ha b hb eq
  rcases List.mem_append.mp ha with ha | ha <;> rcases List.mem_append.mp hb with hb | hb
  · exact old a ha b hb eq
  · have hbEq := List.mem_singleton.mp hb
    subst b
    exact False.elim (Nat.ne_of_lt (newer a ha e (by simp)) eq)
  · have haEq := List.mem_singleton.mp ha
    subst a
    exact False.elim (Nat.ne_of_lt (newer b hb e (by simp)) eq.symm)
  · exact (List.mem_singleton.mp ha).trans (List.mem_singleton.mp hb).symm

private theorem updated_members {s t : DecodedStore} {id new root next history e}
    (oldRead : StorageRoot s id root) (oldValid : ValidRoot root)
    (oldMem : ∀ a, a ∈ floorEntries root ↔ a ∈ history)
    (newRead : StorageRoot t new next) (newValid : ValidRoot next)
    (oldNZ : ∀ a ∈ history, a.value ≠ 0)
    (newNZ : ∀ a ∈ floorEntries next, a.value ≠ 0)
    (nz : e.value ≠ 0) (newer : Older history [e])
    (update : ∃ bound, ∀ fuel, bound ≤ fuel →
      lookup (allocatedPrefix t) e.stamp fuel new = some e.value ∧
      ∀ key, key ≠ e.stamp → lookup (allocatedPrefix t) key fuel new =
        lookup (allocatedPrefix s) key fuel id) :
    ∀ a, a ∈ floorEntries next ↔ a ∈ history ++ [e] := by
  obtain ⟨bound, update⟩ := update
  intro a
  obtain ⟨lb, reads⟩ := oldRead.read_key oldValid a.stamp
  obtain ⟨rb, reaches⟩ := newRead.read_key newValid a.stamp
  let fuel := max bound (max lb rb)
  have old := reads fuel (by dsimp [fuel]; omega)
  have post := reaches fuel (by dsimp [fuel]; omega)
  have effect := update fuel (by dsimp [fuel]; omega)
  have equal_record (b : Entry) (stamp : b.stamp = a.stamp) (value : b.value = a.value) :
      b = a := by cases b; cases a; simp_all
  constructor
  · intro mem
    have result := post.1 a mem rfl
    by_cases same : a.stamp = e.stamp
    · rw [same, effect.1] at result
      have eq := equal_record e same.symm (Option.some.inj result)
      exact List.mem_append_right _ (List.mem_singleton.mpr eq.symm)
    · rw [effect.2 _ same] at result
      rcases old.2 with zero | ⟨b, found, stamp, val⟩
      · exact False.elim (newNZ a mem (Option.some.inj (result.symm.trans zero)))
      · have eq := equal_record b stamp (Option.some.inj (val.symm.trans result))
        exact List.mem_append_left _ ((oldMem a).mp (eq ▸ found))
  · intro mem
    have result : lookup (allocatedPrefix t) a.stamp fuel new = some a.value := by
      rcases List.mem_append.mp mem with oldMemA | last
      · have different := Nat.ne_of_lt (newer a oldMemA e (by simp))
        exact (effect.2 _ different).trans (old.1 _ ((oldMem a).mpr oldMemA) rfl)
      · have eq := List.mem_singleton.mp last
        rw [eq]
        exact effect.1
    rcases post.2 with zero | ⟨b, found, stamp, val⟩
    · have valueNZ : a.value ≠ 0 := by
        rcases List.mem_append.mp mem with oldMemA | last
        · exact oldNZ a oldMemA
        · exact (List.mem_singleton.mp last).symm ▸ nz
      exact False.elim (valueNZ (Option.some.inj (result.symm.trans zero)))
    · have eq := equal_record b stamp (Option.some.inj (val.symm.trans result))
      exact eq ▸ found

/-- A successful pair adds exactly one shared record and keeps every retained
    root readable, including the parent used for the write. -/
theorem TimestampWrite.establishes_history {s t id head new root history e}
    (write : TimestampWrite s t id head new e)
    (valid : WriterStores.Valid s) (parent : Retained s id head root history) :
    WriterStores.Valid t ∧ WriterStores.Extends s t ∧
      Retained t id head root history ∧
      ∃ next, Retained t new t.frozen.lastId next (history ++ [e]) := by
  obtain ⟨frozenValid, frozenFrame, forest, newer, nz⟩ :=
    frozen_append valid.frozen parent.allocated parent.agrees.forest write.frozen
  have width : e.stamp < 2^256 := Nat.lt_of_lt_of_le write.timestampWidth (by decide)
  obtain ⟨patriciaFrame, good, patriciaValid, effect⟩ :=
    write.patricia.preserves parent.input width nz valid.patricia
  have ext : WriterStores.Extends s t := ⟨patriciaFrame, frozenFrame⟩
  obtain ⟨next, reads, shape⟩ := ValidInput.unfold_root good
  have nonzero := reads.nonzero patriciaValid
  have common := updated_members parent.reads parent.agrees.patricia parent.agrees.common
    reads shape parent.agrees.nonzero nonzero nz newer effect
  exact ⟨⟨patriciaValid, frozenValid⟩, ext, parent.frame valid ext, next,
    reads, good, Nat.le_refl _, shape, forest, common,
    unique_append parent.agrees.unique newer, fun item mem => nonzero item ((common item).mpr mem)⟩

/-- Two writes from the same retained parent in a shared append-only store.
    The second uses the parent IDs after the first write has allocated rows. -/
theorem sibling_writes {s t u id head first second root history a b}
    (valid : WriterStores.Valid s) (parent : Retained s id head root history)
    (left : TimestampWrite s t id head first a)
    (right : TimestampWrite t u id head second b) :
    Retained u id head root history ∧
      ∃ l r, Retained u first t.frozen.lastId l (history ++ [a]) ∧
        Retained u second u.frozen.lastId r (history ++ [b]) := by
  obtain ⟨vt, _, pt, l, firstRoot⟩ := left.establishes_history valid parent
  obtain ⟨_, ext, pu, r, secondRoot⟩ := right.establishes_history vt pt
  exact ⟨pu, l, r, firstRoot.frame vt ext, secondRoot⟩

theorem lookup_bounds_after_write {s t id head new root history e}
    (write : TimestampWrite s t id head new e)
    (valid : WriterStores.Valid s) (parent : Retained s id head root history) :
    ∃ next, StorageRoot t.patricia new next ∧
      ∀ probe, ∃ upper, Floor probe (history ++ [e]) (next.bind (Patricia.floor probe)) ∧
        Ceiling probe (history ++ [e]) upper ∧
        floorLookup next probe = word (next.bind (Patricia.floor probe)) ∧
        (∀ value, Inv52.Returns t.frozen t.frozen.lastId probe value ↔ value = word upper) := by
  obtain ⟨_, _, _, next, reached⟩ := write.establishes_history valid parent
  exact ⟨next, reached.reads, lookup_bounds reached.agrees⟩

#print axioms empty_snapshot
#print axioms StorageRoot.frame
#print axioms Retained.frame
#print axioms frozen_append
#print axioms TimestampWrite.establishes_history
#print axioms sibling_writes
#print axioms lookup_bounds_after_write

end Inv41
