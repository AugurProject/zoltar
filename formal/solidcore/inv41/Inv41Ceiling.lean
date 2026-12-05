import Inv41Bounds

namespace Inv41

open Inv52

def entry (s : Store) (id : Nat) : Entry := ⟨(s.nodes id).timestamp, (s.nodes id).value⟩

def Older (xs ys : List Entry) : Prop :=
  ∀ a ∈ xs, ∀ b ∈ ys, a.stamp < b.stamp

inductive Tree (s : Store) : Nat → List Entry → Prop where
  | empty : Tree s 0 []
  | node {id left right : Nat} {xs ys : List Entry} :
      id ≠ 0 → (s.nodes id).left = left → (s.nodes id).right = right →
      Tree s left xs → Tree s right ys →
      Older ys xs → Older (ys ++ xs) [entry s id] →
      Tree s id ((ys ++ xs) ++ [entry s id])

inductive Forest (s : Store) : Nat → List Entry → Prop where
  | empty : Forest s 0 []
  | cons {id tail : Nat} {xs ys : List Entry} :
      id ≠ 0 → (s.nodes id).next = tail → Tree s id xs →
      Forest s tail ys → Older ys xs → Forest s id (ys ++ xs)

private theorem Tree.latest {s : Store} {id : Nat} {xs : List Entry}
    (tree : Tree s id xs) (e : Entry) (he : e ∈ xs) :
    e.stamp ≤ (s.nodes id).timestamp := by
  cases tree with
  | empty => simp at he
  | node _ _ _ _ _ _ order =>
    rcases List.mem_append.mp he with h | h
    · exact Nat.le_of_lt (order _ h (entry s id) (by simp))
    · have eq := List.mem_singleton.mp h
      subst e
      exact Nat.le_refl _

private theorem Tree.alone {s : Store} {id : Nat} {xs : List Entry}
    (tree : Tree s id xs) (nz : id ≠ 0) : entry s id ∈ xs := by
  cases tree with
  | empty => contradiction
  | node => simp

private theorem Tree.miss {s : Store} {id probe : Nat} {xs : List Entry}
    (tree : Tree s id xs) (miss : eligible s probe id = false) : Ceiling probe xs none := by
  intro e he ok
  cases tree with
  | empty => simp at he
  | node nz hl hr lt rt sides order =>
    have bound := Tree.latest (.node nz hl hr lt rt sides order) e he
    simp [eligible, nz, Nat.le_trans ok bound] at miss

private theorem Tree.select {s : Store} {id probe : Nat} {xs : List Entry}
    (tree : Tree s id xs) (ok : eligible s probe id = true) :
    ∃ found, Finishes (nextChild s probe) id found ∧ Ceiling probe xs (some (entry s found)) := by
  induction tree with
  | empty => simp [eligible] at ok
  | @node id left right xs ys nz hl hr lt rt sides order il ir =>
    have stamp : probe ≤ (s.nodes id).timestamp := by simpa [eligible, nz] using ok
    have self : Ceiling probe [entry s id] (some (entry s id)) := by
      simpa [Best, entry] using stamp
    cases rightOK : eligible s probe right with
    | true =>
      obtain ⟨found, path, best⟩ := ir rightOK
      refine ⟨found, .advance (by simp [nextChild, hr, rightOK]) path, ?_⟩
      rcases best with ⟨mem, reach, bound⟩
      refine ⟨by simp [mem], reach, ?_⟩
      intro e he eligible
      rcases List.mem_append.mp he with h | h
      · rcases List.mem_append.mp h with h | h
        · exact bound e h eligible
        · exact Nat.le_of_lt (sides _ mem _ h)
      · exact Nat.le_of_lt (order _ (List.mem_append_left _ mem) _ h)
    | false =>
      cases leftOK : eligible s probe left with
      | true =>
        obtain ⟨found, path, best⟩ := il leftOK
        refine ⟨found, .advance (by simp [nextChild, hr, hl, rightOK, leftOK]) path, ?_⟩
        have both := best_append (rt.miss rightOK) best (fun a ha b hb => Nat.le_of_lt (sides a ha b hb))
        exact best_append both self (fun a ha b hb => Nat.le_of_lt (order a ha b hb))
      | false =>
        refine ⟨id, .stop (by simp [nextChild, hr, hl, rightOK, leftOK]), ?_⟩
        have both := best_append (rt.miss rightOK) (lt.miss leftOK)
          (fun a ha b hb => Nat.le_of_lt (sides a ha b hb))
        exact best_append both self (fun a ha b hb => Nat.le_of_lt (order a ha b hb))

theorem Forest.miss {s : Store} {id probe : Nat} {xs : List Entry}
    (forest : Forest s id xs) (miss : eligible s probe id = false) : Ceiling probe xs none := by
  cases forest with
  | empty => simp [Best]
  | cons nz _ tree _ order =>
    intro e he ok
    rcases List.mem_append.mp he with h | h
    · exact tree.miss miss _ (tree.alone nz) (Nat.le_trans ok (Nat.le_of_lt (order _ h _ (tree.alone nz))))
    · exact tree.miss miss _ h ok

theorem Forest.select {s : Store} {id probe : Nat} {xs : List Entry}
    (forest : Forest s id xs) (ok : eligible s probe id = true) :
    ∃ root found, Finishes (nextRoot s probe) id root ∧ Finishes (nextChild s probe) root found ∧
      Ceiling probe xs (some (entry s found)) := by
  induction forest with
  | empty => simp [eligible] at ok
  | @cons id tail xs ys nz next tree rest order ih =>
    cases tailOK : eligible s probe tail with
    | true =>
      obtain ⟨root, found, rp, cp, mem, reach, bound⟩ := ih tailOK
      refine ⟨root, found, .advance (by simp [nextRoot, next, tailOK]) rp, cp, ?_⟩
      exact ⟨List.mem_append_left _ mem, reach, fun e he good =>
        (List.mem_append.mp he).elim (fun h => bound e h good)
          (fun h => Nat.le_of_lt (order _ mem _ h))⟩
    | false =>
      obtain ⟨found, cp, mem, reach, bound⟩ := tree.select ok
      refine ⟨id, found, .stop (by simp [nextRoot, next, tailOK]), cp, ?_⟩
      exact ⟨List.mem_append_right _ mem, reach, fun e he good =>
        (List.mem_append.mp he).elim (fun h => False.elim (rest.miss tailOK e h good))
          (fun h => bound e h good)⟩

theorem frozen_ceiling {s : Store} {head probe : Nat} {history : List Entry}
    (forest : Forest s head history) :
    ∃ answer, Ceiling probe history answer ∧ ∀ v, Returns s head probe v ↔ v = word answer := by
  cases ok : eligible s probe head with
  | false =>
    exact ⟨none, forest.miss ok, fun v => by simp [Returns, ok, word]⟩
  | true =>
    obtain ⟨root, found, rp, cp, best⟩ := forest.select ok
    have run : Returns s head probe (word (some (entry s found))) :=
      Or.inr ⟨ok, root, found, rp, cp, rfl⟩
    exact ⟨some (entry s found), best,
      fun v => ⟨fun h => returns_unique h run, fun h => h ▸ run⟩⟩

end Inv41
