import Inv41Agreement

namespace Inv41

open Inv52

/-- All previously allocated rows, including the zero sentinel, remain readable. -/
def FrozenExtends (s t : Store) : Prop :=
  s.lastId ≤ t.lastId ∧ ∀ id, id ≤ s.lastId → t.nodes id = s.nodes id

private theorem Tree.frame {s t : Store} {id xs}
    (tree : Tree s id xs) (valid : Valid s) (bound : id ≤ s.lastId)
    (ext : FrozenExtends s t) : Tree t id xs := by
  induction tree with
  | empty => exact .empty
  | @node id l r xs ys nz hl hr _ _ older latest il ir =>
    have row := ext.2 id bound
    have links := (valid.allocated id (Nat.pos_of_ne_zero nz) bound).2
    have lb : l ≤ s.lastId := by have := links.1; omega
    have rb : r ≤ s.lastId := by have := links.2.1; omega
    have record : entry t id = entry s id := by simp [entry, row]
    rw [← record] at latest ⊢
    exact .node nz ((congrArg Node.left row).trans hl) ((congrArg Node.right row).trans hr) (il lb) (ir rb) older latest

theorem Forest.frame {s t : Store} {id xs}
    (forest : Forest s id xs) (valid : Valid s) (bound : id ≤ s.lastId)
    (ext : FrozenExtends s t) : Forest t id xs := by
  induction forest with
  | empty => exact .empty
  | cons nz next tree _ older ih =>
    have link := (valid.allocated _ (Nat.pos_of_ne_zero nz) bound).2.2.2
    exact .cons nz ((congrArg Node.next (ext.2 _ bound)).trans next) (tree.frame valid bound ext)
      (ih (by omega)) older

private theorem Tree.root_mem {s id xs} (tree : Tree s id xs) (nz : id ≠ 0) :
    entry s id ∈ xs := by
  cases tree with
  | empty => contradiction
  | node => simp

private theorem Tree.head_latest {s id xs} (tree : Tree s id xs) :
    ∀ e ∈ xs, e.stamp ≤ (s.nodes id).timestamp := by
  cases tree with
  | empty => simp
  | node _ _ _ _ _ _ older =>
    intro e mem
    rcases List.mem_append.mp mem with early | last
    · exact Nat.le_of_lt (older e early (entry s id) (by simp))
    · have eq := List.mem_singleton.mp last
      exact eq ▸ Nat.le_refl _

private theorem Forest.head_latest {s id xs} (forest : Forest s id xs) :
    ∀ e ∈ xs, e.stamp ≤ (s.nodes id).timestamp := by
  cases forest with
  | empty => simp
  | cons nz _ tree _ older =>
    intro e mem
    rcases List.mem_append.mp mem with early | late
    · exact Nat.le_of_lt (older e early _ (tree.root_mem nz))
    · exact tree.head_latest e late

theorem append_newer {s t : Store} {head history e}
    (forest : Forest s head history)
    (success : append s head e.stamp e.value = some t) : Older history [e] := by
  intro old mem item hi
  have eq := List.mem_singleton.mp hi
  subst item
  have nz : head ≠ 0 := by
    intro zero
    subst head
    cases forest with
    | empty => simp at mem
    | cons nz => exact nz rfl
  have strict : (s.nodes head).timestamp < e.stamp := by
    by_contra le
    have bad : e.value = 0 ∨ head ≠ 0 ∧ e.stamp ≤ (s.nodes head).timestamp :=
      Or.inr ⟨nz, Nat.le_of_not_gt le⟩
    simp only [append, ite_eq_left bad] at success
    contradiction
  exact Nat.lt_of_le_of_lt (forest.head_latest old mem) strict

private theorem older_append_right {xs ys zs : List Entry}
    (left : Older xs ys) (right : Older xs zs) : Older xs (ys ++ zs) := by
  intro a ha b hb
  exact (List.mem_append.mp hb).elim (left a ha b) (right a ha b)

theorem frozen_append {s t : Store} {head history e}
    (valid : Valid s) (bound : head ≤ s.lastId) (forest : Forest s head history)
    (success : append s head e.stamp e.value = some t) :
    Valid t ∧ FrozenExtends s t ∧ Forest t t.lastId (history ++ [e]) ∧
      Older history [e] ∧ e.value ≠ 0 := by
  have newer := append_newer forest success
  have good := append_valid valid bound success
  obtain ⟨counter, _, row, _, alloc⟩ := allocation valid success
  have ext : FrozenExtends s t :=
    ⟨by omega, fun id live => alloc id (by omega)⟩
  have newNZ : t.lastId ≠ 0 := by omega
  have old := forest.frame valid bound ext
  refine ⟨good, ext, ?_, newer, (append_result success).2⟩
  cases join : joins s head with
  | false =>
    rw [leaf_fields s head e.stamp e.value join] at row
    have record : entry t t.lastId = e := by cases e; simp [entry, row]
    have singleton : Tree t t.lastId [e] := by
      rw [← record]
      exact .node newNZ (by simp [row]) (by simp [row]) .empty .empty
        (by simp [Older]) (by simp [Older])
    exact .cons newNZ (by simp [row]) singleton old newer
  | true =>
    have tailNZ := ((joins_iff s head).mp join).1
    cases forest with
    | empty => simp [no_join_zero valid] at join
    | @cons _ tail xs ys nz next top rest older =>
      cases rest with
      | empty => exact False.elim (tailNZ next)
      | @cons _ previous zs ws snz secondNext secondTree earlier earlierOrder =>
        have tid : tail ≤ s.lastId := by
          have link := (valid.allocated _ (Nat.pos_of_ne_zero nz) bound).2.2.2
          omega
        have eid : previous ≤ s.lastId := by
          have link := (valid.allocated _ (Nat.pos_of_ne_zero snz) tid).2.2.2
          omega
        rw [join_fields s head e.stamp e.value join, next, secondNext] at row
        have record : entry t t.lastId = e := by cases e; simp [entry, row]
        have sides : Older zs xs := fun a ha b hb => older a (List.mem_append_right _ ha) b hb
        have newest : Older (zs ++ xs) [e] := by
          intro a ha b hb
          exact newer a (by simpa only [List.append_assoc] using List.mem_append_right ws ha) b hb
        have combined : Tree t t.lastId ((zs ++ xs) ++ [e]) := by
          rw [← record] at newest ⊢
          exact .node newNZ (by simp [row]) (by simp [row])
            (top.frame valid bound ext) (secondTree.frame valid tid ext) sides newest
        have beforeTop : Older ws xs := fun a ha b hb => older a (List.mem_append_left _ ha) b hb
        have beforeNew : Older ws [e] := fun a ha b hb =>
          newer a (List.mem_append_left _ (List.mem_append_left _ ha)) b hb
        have result := Forest.cons newNZ (show (t.nodes t.lastId).next = previous by simp [row])
          combined (earlier.frame valid eid ext)
          (older_append_right (older_append_right earlierOrder beforeTop) beforeNew)
        simpa only [List.append_assoc] using result

end Inv41
