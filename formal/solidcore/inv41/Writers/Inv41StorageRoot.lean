import Inv41Agreement
import Inv16Tree

namespace Inv41

open Inv16FreshRoot

/-- Unfold the allocated rows at a numeric root, preserving branch routing data
    and complete leaf records. The row encodes the split index plus one. -/
inductive Unfolds (s : Inv16FreshRoot.Store) : Nat → Patricia → Prop where
  | leaf {id k v} : id ≠ 0 → s id = some (.leaf k v) → Unfolds s id (.leaf ⟨k, v⟩)
  | branch {id rep split l r left right} :
    id ≠ 0 → s id = some (.branch rep (split + 1) l r) →
    Unfolds s l left → Unfolds s r right → Unfolds s id (.branch rep split left right)

def StorageRoot (s : DecodedStore) (id : Nat) : Option Patricia → Prop
  | none => id = 0
  | some tree => Unfolds (allocatedPrefix s) id tree

theorem rows_frame {s t : DecodedStore} (ext : RowsExtend s t) :
    FreshExtension (allocatedPrefix s) (allocatedPrefix t) := by
  intro id node read
  by_cases live : 0 < id ∧ id ≤ s.lastId
  · have retained : 0 < id ∧ id ≤ t.lastId := ⟨live.1, Nat.le_trans live.2 ext.1⟩
    simpa [allocatedPrefix, retained, ext.2 id live.1 live.2] using
      (show some (s.nodes id).decode = some node from by simpa [allocatedPrefix, live] using read)
  · simp [allocatedPrefix, live] at read

theorem StorageRoot.frame {s t id root} (rootAt : StorageRoot s id root)
    (ext : RowsExtend s t) : StorageRoot t id root := by
  cases root with
  | none => exact rootAt
  | some tree =>
    change Unfolds (allocatedPrefix s) id tree at rootAt
    induction rootAt with
    | leaf nz read => exact .leaf nz (rows_frame ext _ _ read)
    | branch nz read _ _ il ir => exact .branch nz (rows_frame ext _ _ read) il ir

private theorem prefix_div {key rep cut} (agree : SharesPrefix cut rep key) :
    key / 2^cut = rep / 2^cut := by
  apply Nat.eq_of_testBit_eq
  intro i
  rw [Nat.testBit_div_two_pow, Nat.testBit_div_two_pow]
  exact agree _ (by omega)

private theorem side_div {key rep split : Nat} {side : Bool}
    (upper : key / 2^(split + 1) = rep / 2^(split + 1))
    (bit : key.testBit split = side) :
    key / 2^split = 2 * (rep / 2^(split + 1)) + (if side then 1 else 0) := by
  rw [Nat.pow_succ, ← Nat.div_div_eq_div_mul] at upper
  rw [Nat.testBit_eq_decide_div_mod_eq] at bit
  cases side <;> simp [Nat.pow_succ] at bit ⊢ <;> omega

private theorem valid_unfolds {s id rep bit} (valid : ValidPatricia s id rep bit) :
    ∃ tree, Unfolds s id tree ∧ tree.Valid ∧
      ∀ e ∈ tree.entries, SharesPrefix bit rep e.stamp := by
  induction valid with
  | leaf nz read _ =>
    exact ⟨_, .leaf nz read, .leaf _, by simp [Patricia.entries, SharesPrefix]⟩
  | @branch id a b split l r lb rb nz read _ _ lh rh leftBit rightBit same _ il ir =>
    obtain ⟨lt, lr, lv, lp⟩ := il
    obtain ⟨rt, rr, rv, rp⟩ := ir
    have leftSide e (mem : e ∈ lt.entries) :
        e.stamp / 2^split = 2 * (a / 2^(split + 1)) := by
      simpa using side_div
        (prefix_div (fun i hi => lp e mem i (by omega)))
        ((lp e mem split lh).trans leftBit)
    have rightSide e (mem : e ∈ rt.entries) :
        e.stamp / 2^split = 2 * (a / 2^(split + 1)) + 1 := by
      have agree : SharesPrefix (split + 1) a e.stamp :=
        fun i hi => (rp e mem i (by omega)).trans (same i hi)
      simpa using side_div (prefix_div agree) ((rp e mem split rh).trans rightBit)
    refine ⟨_, .branch nz read lr rr, .branch lv rv leftSide rightSide, ?_⟩
    intro e mem i hi
    rcases List.mem_append.mp mem with mr | ml
    · exact (rp e mr i (by omega)).trans (same i hi)
    · exact lp e ml i (by omega)

theorem ValidInput.unfold_root {s id} (valid : ValidInput s id) :
    ∃ root, StorageRoot s id root ∧ ValidRoot root := by
  rcases valid with rfl | ⟨_, _, h⟩
  · exact ⟨none, rfl, trivial⟩
  · obtain ⟨tree, reads, good, _⟩ := valid_unfolds h
    exact ⟨some tree, reads, good⟩

private theorem routed {rep split : Nat} {l r : Patricia}
    (valid : (.branch rep split l r : Patricia).Valid) :
    (∀ e ∈ l.entries, e.stamp.testBit split = false) ∧
    (∀ e ∈ r.entries, e.stamp.testBit split = true) := by
  cases valid with
  | branch _ _ left right =>
    constructor
    · intro e mem
      rw [Nat.testBit_eq_decide_div_mod_eq, left e mem]
      simp
    · intro e mem
      rw [Nat.testBit_eq_decide_div_mod_eq, right e mem]
      simp

private theorem Unfolds.read_key {s id tree} (reads : Unfolds s id tree)
    (valid : tree.Valid) (key : Nat) :
    ∃ bound, ∀ fuel, bound ≤ fuel →
      (∀ e ∈ tree.entries, e.stamp = key → lookup s key fuel id = some e.value) ∧
      (lookup s key fuel id = some 0 ∨
        ∃ e ∈ tree.entries, e.stamp = key ∧ lookup s key fuel id = some e.value) := by
  induction reads with
  | @leaf id k v nz read =>
    refine ⟨1, ?_⟩
    intro fuel enough
    cases fuel with
    | zero => omega
    | succ fuel =>
      by_cases eq : k = key <;> simp [lookup, nz, read, Patricia.entries, eq]
  | @branch id rep split l r left right nz read _ _ il ir =>
    have ⟨leftSide, rightSide⟩ := routed valid
    cases valid with
    | branch lv rv _ _ =>
      obtain ⟨lb, lread⟩ := il lv
      obtain ⟨rb, rread⟩ := ir rv
      refine ⟨max lb rb + 1, ?_⟩
      intro fuel enough
      cases fuel with
      | zero => omega
      | succ fuel =>
        have hl := lread fuel (by omega)
        have hr := rread fuel (by omega)
        cases side : key.testBit split with
        | false =>
          simp only [lookup, nz, ite_false, read, Nat.add_sub_cancel, side, Bool.false_eq_true]
          exact ⟨fun e mem eq => (List.mem_append.mp mem).elim
            (fun h => by have bad := rightSide e h; rw [eq, side] at bad; contradiction)
            (fun h => hl.1 e h eq),
            hl.2.imp_right fun ⟨e, mem, eq, found⟩ =>
              ⟨e, List.mem_append_right _ mem, eq, found⟩⟩
        | true =>
          simp only [lookup, nz, ite_false, read, Nat.add_sub_cancel, side, ite_true]
          exact ⟨fun e mem eq => (List.mem_append.mp mem).elim (fun h => hr.1 e h eq)
            (fun h => by have bad := leftSide e h; rw [eq, side] at bad; contradiction),
            hr.2.imp_right fun ⟨e, mem, eq, found⟩ =>
              ⟨e, List.mem_append_left _ mem, eq, found⟩⟩

theorem StorageRoot.read_key {s id root} (reads : StorageRoot s id root)
    (valid : ValidRoot root) (key : Nat) :
    ∃ bound, ∀ fuel, bound ≤ fuel →
      (∀ e ∈ floorEntries root, e.stamp = key →
        lookup (allocatedPrefix s) key fuel id = some e.value) ∧
      (lookup (allocatedPrefix s) key fuel id = some 0 ∨
        ∃ e ∈ floorEntries root, e.stamp = key ∧
          lookup (allocatedPrefix s) key fuel id = some e.value) := by
  cases root with
  | none =>
    have zero : id = 0 := reads
    subst id
    exact ⟨0, fun fuel _ => by cases fuel <;> simp [floorEntries, lookup]⟩
  | some tree => exact Unfolds.read_key reads valid key

end Inv41
