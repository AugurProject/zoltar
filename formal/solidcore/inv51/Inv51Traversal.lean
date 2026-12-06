import Inv51Insert

namespace Inv51

theorem insert_entries (x : Entry) (t : Tree) :
    (insert x t).entries.Perm (x :: t.entries) := by
  induction t with
  | empty => exact List.Perm.refl _
  | node i p n l r IL IR =>
    simp only [insert]
    split
    · rw [(repair_content ..).1]
      simpa only [Tree.entries, List.append_assoc] using! IL.append_right ([(i,p,n)] ++ r.entries)
    · rw [(repair_content ..).1]
      change (l.entries ++ [(i,p,n)] ++ (insert x r).entries).Perm
        (x :: (l.entries ++ [(i,p,n)] ++ r.entries))
      exact (IR.append_left _).trans List.perm_middle

theorem insert_weight (x : Entry) (t : Tree) :
    (insert x t).weight = t.weight + x.2.2 := by
  induction t with
  | empty => simp [insert, Tree.weight]
  | node i p n l r IL IR =>
    simp only [insert]
    split <;> rw [(repair_content ..).2] <;> simp only [Tree.weight, IL, IR] <;> omega

theorem entries_length (t : Tree) : t.entries.length = t.size := by
  induction t with
  | empty => rfl
  | node i p n l r IL IR =>
    simp only [Tree.entries, Tree.size, List.length_append, List.length_cons, List.length_nil, IL, IR]
    omega

theorem insert_size (x : Entry) (t : Tree) : (insert x t).size = t.size + 1 := by
  have h := (insert_entries x t).length_eq
  simpa only [List.length_cons, entries_length] using h

theorem precedes_trans {a b c : Entry} (ab : precedes a b) (bc : precedes b c) :
    precedes a c := before_trans _ _ _ _ _ _ ab bc

theorem sorted_node (a : Entry) (l r : Tree) :
    (branch a l r).ordered ↔
      l.ordered ∧ r.ordered ∧ (∀ b ∈ l.entries, precedes b a) ∧ (∀ b ∈ r.entries, precedes a b) := by
  change (l.entries ++ [a] ++ r.entries).Pairwise precedes ↔ _
  constructor
  · intro h
    obtain ⟨hl,hr,cross⟩ := List.pairwise_append.mp h
    obtain ⟨hl,_,left⟩ := List.pairwise_append.mp hl
    exact ⟨hl,hr,fun b hb => left b hb a (by simp),fun b hb => cross a (by simp) b hb⟩
  · rintro ⟨hl,hr,left,right⟩
    apply List.pairwise_append.mpr
    refine ⟨List.pairwise_append.mpr ⟨hl, by simp, ?_⟩, hr, ?_⟩
    · intro b hb c hc
      simpa using List.mem_singleton.mp hc ▸ left b hb
    · intro b hb c hc
      rcases List.mem_append.mp hb with hb | hb
      · exact precedes_trans (left b hb) (right c hc)
      · exact List.mem_singleton.mp hb ▸ right c hc

theorem insert_ordered (x : Entry) (t : Tree) (sorted : t.ordered)
    (fresh : ∀ b ∈ t.entries, b.1 ≠ x.1) : (insert x t).ordered := by
  induction t with
  | empty => simp [insert, Tree.ordered, Tree.entries]
  | node i p n l r IL IR =>
    let a : Entry := (i,p,n)
    obtain ⟨L,R,left,right⟩ := (sorted_node a l r).mp sorted
    have oldLeft : ∀ b ∈ l.entries, b.1 ≠ x.1 :=
      fun b hb => fresh b (by simp [Tree.entries, hb])
    have oldRight : ∀ b ∈ r.entries, b.1 ≠ x.1 :=
      fun b hb => fresh b (by simp [Tree.entries, hb])
    have distinct : a.1 ≠ x.1 := fresh a (by simp [Tree.entries, a])
    change (if precedes x a then repair x a (insert x l) r else repair x a l (insert x r)).ordered
    by_cases h : precedes x a
    · rw [ite_eq_left h]
      unfold Tree.ordered
      rw [(repair_content ..).1]
      apply (sorted_node a _ _).mpr
      refine ⟨IL L oldLeft,R,?_,right⟩
      intro b hb
      rcases List.mem_cons.mp ((insert_entries x l).mem_iff.mp hb) with hb | hb
      · exact hb ▸ h
      · exact left b hb
    · rw [ite_eq_right h]
      unfold Tree.ordered
      rw [(repair_content ..).1]
      apply (sorted_node a _ _).mpr
      refine ⟨L,IR R oldRight,left,?_⟩
      intro b hb
      rcases List.mem_cons.mp ((insert_entries x r).mem_iff.mp hb) with hb | hb
      · exact hb ▸ (before_total a.2.1 a.1 x.2.1 x.1 distinct).resolve_right h
      · exact right b hb

end Inv51
