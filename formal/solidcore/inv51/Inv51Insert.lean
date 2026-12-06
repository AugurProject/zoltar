import Inv51Order

namespace Inv51

abbrev Entry := Nat × Nat × Nat

def precedes (a b : Entry) : Prop := before a.2.1 a.1 b.2.1 b.1

instance (a b : Entry) : Decidable (precedes a b) := by
  unfold precedes before
  infer_instance

abbrev branch (a : Entry) := Tree.node a.1 a.2.1 a.2.2

def rotateLeft : Tree → Tree
  | .node i p n l (.node j q v m r) => leftAfter i p n j q v l m r
  | t => t

def rotateRight : Tree → Tree
  | .node j q v (.node i p n l m) r => leftBefore i p n j q v l m r
  | t => t

def rootEntry : Tree → Entry
  | .empty => (0,0,0)
  | .node i p n _ _ => (i,p,n)

def repair (x a : Entry) (l r : Tree) : Tree :=
  if l.height > r.height + 1 then
    rotateRight (branch a (if precedes x (rootEntry l) then l else rotateLeft l) r)
  else if r.height > l.height + 1 then
    rotateLeft (branch a l (if precedes x (rootEntry r) then rotateRight r else r))
  else branch a l r

def insert (x : Entry) : Tree → Tree
  | .empty => branch x .empty .empty
  | .node i p n l r =>
    let a := (i,p,n)
    if precedes x a then repair x a (insert x l) r
    else repair x a l (insert x r)

theorem left_content (t : Tree) :
    (rotateLeft t).entries = t.entries ∧ (rotateLeft t).weight = t.weight := by
  cases t with
  | empty => exact ⟨rfl, rfl⟩
  | node i p n l r =>
    cases r with
    | empty => exact ⟨rfl, rfl⟩
    | node j q v m r => exact ⟨left_entries i p n j q v l m r, left_weight i p n j q v l m r⟩

theorem right_content (t : Tree) :
    (rotateRight t).entries = t.entries ∧ (rotateRight t).weight = t.weight := by
  cases t with
  | empty => exact ⟨rfl, rfl⟩
  | node j q v l r =>
    cases l with
    | empty => exact ⟨rfl, rfl⟩
    | node i p n l m => exact ⟨right_entries i p n j q v l m r, right_weight i p n j q v l m r⟩

theorem repair_content (x a : Entry) (l r : Tree) :
    (repair x a l r).entries = (branch a l r).entries ∧
    (repair x a l r).weight = (branch a l r).weight := by
  unfold repair
  split
  · rw [(right_content _).1, (right_content _).2]
    split
    · exact ⟨rfl,rfl⟩
    · simp [Tree.entries, Tree.weight, (left_content l).1, (left_content l).2]
  · split
    · rw [(left_content _).1, (left_content _).2]
      split
      · simp [Tree.entries, Tree.weight, (right_content r).1, (right_content r).2]
      · exact ⟨rfl,rfl⟩
    · exact ⟨rfl,rfl⟩

-- A child which grew and causes an imbalance has unequal grandchild heights.
-- The comparator identifies the taller grandchild.
def direction (x : Entry) (t : Tree) : Prop :=
  match t with
  | .empty => False
  | .node i p n l r =>
    t.height = 1 ∨
      (if precedes x (i,p,n) then l.height = r.height + 1 else r.height = l.height + 1)

def Growth (x : Entry) (old new : Tree) : Prop :=
  new.balanced ∧ old.height ≤ new.height ∧ new.height ≤ old.height + 1 ∧
    (old.height < new.height → direction x new)

theorem heavyLeft (x a : Entry) (l r : Tree)
    (L : l.balanced) (R : r.balanced) (heavy : l.height = r.height + 2)
    (dir : direction x l) :
    (repair x a l r).balanced ∧ (repair x a l r).height = l.height := by
  cases l with
  | empty => simp [direction] at dir
  | node i p n u v =>
    simp only [direction] at dir
    simp only [Tree.balanced, Tree.height] at L heavy
    have test : (Tree.node i p n u v).height > r.height + 1 := by
      simp only [Tree.height]; omega
    rw [repair, ite_eq_left test, rootEntry]
    rcases L with ⟨U,V,uv,vu⟩
    by_cases h : precedes x (i,p,n)
    · rw [ite_eq_left h]
      simp only [ite_eq_left h, Tree.height] at dir
      change (Tree.node i p n u (branch a v r)).balanced ∧
        (Tree.node i p n u (branch a v r)).height = _
      simp only [Tree.balanced, Tree.height]
      exact ⟨⟨U,⟨V,R,by omega,by omega⟩,by omega,by omega⟩,by omega⟩
    · rw [ite_eq_right h]
      simp only [ite_eq_right h, Tree.height] at dir
      cases v with
      | empty => simp [Tree.height] at dir heavy uv vu; omega
      | node j q w v₁ v₂ =>
        change (Tree.node j q w (.node i p n u v₁) (branch a v₂ r)).balanced ∧
          (Tree.node j q w (.node i p n u v₁) (branch a v₂ r)).height = _
        simp only [Tree.balanced, Tree.height] at V ⊢
        simp only [Tree.height] at uv vu dir heavy
        rcases V with ⟨V₁,V₂,h₁,h₂⟩
        exact ⟨⟨⟨U,V₁,by omega,by omega⟩,⟨V₂,R,by omega,by omega⟩,by omega,by omega⟩,by omega⟩

theorem heavyRight (x a : Entry) (l r : Tree)
    (L : l.balanced) (R : r.balanced) (heavy : r.height = l.height + 2)
    (dir : direction x r) :
    (repair x a l r).balanced ∧ (repair x a l r).height = r.height := by
  cases r with
  | empty => simp [direction] at dir
  | node i p n u v =>
    simp only [direction] at dir
    simp only [Tree.balanced, Tree.height] at R heavy
    have test : (Tree.node i p n u v).height > l.height + 1 := by
      simp only [Tree.height]; omega
    have notLeft : ¬ l.height > (Tree.node i p n u v).height + 1 := by
      simp only [Tree.height]; omega
    rw [repair, ite_eq_right notLeft, ite_eq_left test, rootEntry]
    rcases R with ⟨U,V,uv,vu⟩
    by_cases h : precedes x (i,p,n)
    · rw [ite_eq_left h]
      simp only [ite_eq_left h, Tree.height] at dir
      cases u with
      | empty => simp [Tree.height] at dir heavy uv vu; omega
      | node j q w u₁ u₂ =>
        change (Tree.node j q w (branch a l u₁) (.node i p n u₂ v)).balanced ∧
          (Tree.node j q w (branch a l u₁) (.node i p n u₂ v)).height = _
        simp only [Tree.balanced, Tree.height] at U ⊢
        simp only [Tree.height] at uv vu dir heavy
        rcases U with ⟨U₁,U₂,h₁,h₂⟩
        exact ⟨⟨⟨L,U₁,by omega,by omega⟩,⟨U₂,V,by omega,by omega⟩,by omega,by omega⟩,by omega⟩
    · rw [ite_eq_right h]
      simp only [ite_eq_right h, Tree.height] at dir
      change (Tree.node i p n (branch a l u) v).balanced ∧
        (Tree.node i p n (branch a l u) v).height = _
      simp only [Tree.balanced, Tree.height]
      exact ⟨⟨⟨L,U,by omega,by omega⟩,V,by omega,by omega⟩,by omega⟩

theorem insert_growth (x : Entry) (t : Tree) (valid : t.balanced) :
    Growth x t (insert x t) := by
  induction t with
  | empty => exact ⟨⟨trivial,trivial,by decide,by decide⟩,by simp [insert, Tree.height],by simp [insert, Tree.height],fun _ => Or.inl rfl⟩
  | node i p n l r IL IR =>
    rcases valid with ⟨L,R,lr,rl⟩
    simp only [insert]
    by_cases h : precedes x (i,p,n)
    · rw [ite_eq_left h]
      rcases IL L with ⟨newL,lo,hi,dir⟩
      by_cases heavy : (insert x l).height > r.height + 1
      · have result := heavyLeft x (i,p,n) (insert x l) r newL R (by omega) (dir (by omega))
        refine ⟨result.1, ?_, ?_, ?_⟩ <;> simp only [Tree.height, result.2] <;> omega
      · have other : ¬ r.height > (insert x l).height + 1 := by omega
        rw [repair, ite_eq_right heavy, ite_eq_right other]
        refine ⟨⟨newL,R,by omega,by omega⟩, ?_, ?_, ?_⟩
        · simp only [Tree.height]; omega
        · simp only [Tree.height]; omega
        · simp only [Tree.height, direction, ite_eq_left h]
          intro grows
          exact Or.inr (by omega)
    · rw [ite_eq_right h]
      rcases IR R with ⟨newR,lo,hi,dir⟩
      by_cases heavy : (insert x r).height > l.height + 1
      · have result := heavyRight x (i,p,n) l (insert x r) L newR (by omega) (dir (by omega))
        refine ⟨result.1, ?_, ?_, ?_⟩ <;> simp only [Tree.height, result.2] <;> omega
      · have other : ¬ l.height > (insert x r).height + 1 := by omega
        rw [repair, ite_eq_right other, ite_eq_right heavy]
        refine ⟨⟨L,newR,by omega,by omega⟩, ?_, ?_, ?_⟩
        · simp only [Tree.height]; omega
        · simp only [Tree.height]; omega
        · simp only [Tree.height, direction, ite_eq_right h]
          intro grows
          exact Or.inr (by omega)

end Inv51
