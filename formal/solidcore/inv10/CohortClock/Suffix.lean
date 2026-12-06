import History

namespace Inv10.TreeClock.CohortClock

def lastPrice : Tree → Nat
  | .leaf k _ => k.price
  | .branch _ _ right => lastPrice right

def PriceOrdered : Tree → Prop
  | .leaf .. => True
  | .branch _ left right =>
    PriceOrdered left ∧ PriceOrdered right ∧ lastPrice left ≤ (firstKey right).price

def overwrite (tree : Tree) (epoch : Nat) : Tree :=
  match tree with
  | .leaf k _ => .leaf k epoch
  | .branch _ left right => .branch epoch left right

-- Mirrors the loop's whole-subtree, empty-suffix and boundary descent cases.
def suffix (price epoch : Nat) (tree : Tree) : Tree :=
  if price ≤ (firstKey tree).price then overwrite tree epoch
  else if lastPrice tree < price then tree
  else match tree with
    | .leaf .. => tree
    | .branch stamp left right =>
      if (firstKey right).price < price then .branch stamp left (suffix price epoch right)
      else .branch stamp (suffix price epoch left) (overwrite right epoch)

theorem ordered_extrema {tree : Tree} (ordered : PriceOrdered tree) :
    (firstKey tree).price ≤ lastPrice tree := by
  induction tree with
  | leaf => exact Nat.le_refl _
  | branch stamp left right il ir =>
    obtain ⟨ol, or, lr⟩ := ordered
    exact Nat.le_trans (il ol) (Nat.le_trans lr (ir or))

theorem row_between {tree : Tree} {carry : Nat} {row : Row}
    (ordered : PriceOrdered tree) (mem : row ∈ rows carry tree) :
    (firstKey tree).price ≤ row.1.price ∧ row.1.price ≤ lastPrice tree := by
  induction tree generalizing carry with
  | leaf key stamp => simp [rows] at mem; subst row; exact ⟨Nat.le_refl _, Nat.le_refl _⟩
  | branch stamp left right il ir =>
    obtain ⟨ol, or, lr⟩ := ordered
    simp only [rows, List.mem_append] at mem
    cases mem with
    | inl ml =>
      obtain ⟨lower, upper⟩ := il ol ml
      exact ⟨lower, Nat.le_trans upper (Nat.le_trans lr (ordered_extrema or))⟩
    | inr mr =>
      obtain ⟨lower, upper⟩ := ir or mr
      exact ⟨Nat.le_trans (ordered_extrema (tree := left) ol) (Nat.le_trans lr lower), upper⟩

theorem row_carry {tree : Tree} {carry : Nat} {row : Row}
    (mem : row ∈ rows carry tree) : carry ≤ row.2 := by
  induction tree generalizing carry with
  | leaf key stamp =>
    simp [rows] at mem
    subst row
    exact Nat.le_max_left ..
  | branch stamp left right il ir =>
    rcases List.mem_append.mp mem with ml | mr
    · exact Nat.le_trans (Nat.le_max_left ..) (il ml)
    · exact Nat.le_trans (Nat.le_max_left ..) (ir mr)

theorem raise_row {tree : Tree} {carry epoch : Nat} {row : Row}
    (mem : row ∈ rows carry tree) :
    (row.1, max epoch row.2) ∈ rows (max epoch carry) tree := by
  induction tree generalizing carry with
  | leaf key stamp =>
    simp [rows] at mem
    subst row
    simp [rows, Nat.max_assoc]
  | branch stamp left right il ir =>
    simp only [rows, List.mem_append] at mem ⊢
    rw [Nat.max_assoc]
    exact mem.elim (fun h => Or.inl (il h)) (fun h => Or.inr (ir h))

theorem overwrite_row {tree : Tree} {carry epoch : Nat} {row : Row}
    (mem : row ∈ rows carry tree) (bound : row.2 ≤ epoch) :
    (row.1, epoch) ∈ rows carry (overwrite tree epoch) := by
  have hc := Nat.le_trans (row_carry mem) bound
  cases tree with
  | leaf key stamp =>
    simp [rows] at mem
    subst row
    simp [rows, overwrite, Nat.max_eq_right hc]
  | branch stamp left right =>
    simp only [rows, List.mem_append] at mem
    simp only [overwrite, rows, List.mem_append, Nat.max_eq_right hc]
    rcases mem with ml | mr
    · have h := raise_row (epoch := epoch) ml
      have hb := Nat.le_trans (row_carry ml) bound
      simpa only [Nat.max_eq_left bound, Nat.max_eq_left hb] using Or.inl h
    · have h := raise_row (epoch := epoch) mr
      have hb := Nat.le_trans (row_carry mr) bound
      simpa only [Nat.max_eq_left bound, Nat.max_eq_left hb] using Or.inr h

theorem suffix_row {tree : Tree} {carry price epoch : Nat} {row : Row}
    (ordered : PriceOrdered tree) (mem : row ∈ rows carry tree) (bound : row.2 ≤ epoch) :
    (row.1, if price ≤ row.1.price then epoch else row.2) ∈ rows carry (suffix price epoch tree) := by
  have ⟨lower, upper⟩ := row_between ordered mem
  rw [suffix.eq_def]
  split
  · rename_i h
    rw [ite_eq_left (Nat.le_trans h lower)]
    exact overwrite_row mem bound
  split
  · rename_i h
    simpa [ite_eq_right (by omega : ¬ price ≤ row.1.price)] using mem
  next low high =>
    cases tree with
    | leaf key stamp =>
      exact False.elim (high (Nat.lt_of_not_ge low))
    | branch stamp left right =>
      obtain ⟨ol, or, lr⟩ := ordered
      simp only [rows, List.mem_append] at mem
      change _ ∈ rows carry (if (firstKey right).price < price then
        Tree.branch stamp left (suffix price epoch right)
        else Tree.branch stamp (suffix price epoch left) (overwrite right epoch))
      by_cases rightBad : (firstKey right).price < price
      · rw [ite_eq_left rightBad]
        simp only [rows, List.mem_append]
        rcases mem with ml | mr
        · have upperLeft := (row_between ol ml).2
          exact Or.inl (by simpa [ite_eq_right (by omega : ¬ price ≤ row.1.price)] using ml)
        · exact Or.inr (suffix_row or mr bound)
      · rw [ite_eq_right rightBad]
        simp only [rows, List.mem_append]
        rcases mem with ml | mr
        · exact Or.inl (suffix_row ol ml bound)
        · have lowerRight := (row_between or mr).1
          rw [ite_eq_left (Nat.le_trans (Nat.le_of_not_gt rightBad) lowerRight)]
          exact Or.inr (overwrite_row mr bound)
termination_by tree

#print axioms ordered_extrema
#print axioms row_between
#print axioms row_carry
#print axioms raise_row
#print axioms overwrite_row
#print axioms suffix_row

end Inv10.TreeClock.CohortClock
