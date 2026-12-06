import Lean

namespace Inv23

inductive Outcome where
  | invalid | yes | no | none
  deriving DecidableEq

-- The verifier's three independent uint8 increments, starting from zero.
def hit (balance threshold : Nat) : Nat := if threshold ≤ balance then 1 else 0
def count (a b c t : Nat) : Nat := hit a t + hit b t + hit c t
def reached (a b c t : Nat) : Bool := decide (2 ≤ count a b c t)

def between (x y z : Nat) : Prop := (y ≤ x ∧ x ≤ z) ∨ (z ≤ x ∧ x ≤ y)
instance (x y z : Nat) : Decidable (between x y z) :=
  inferInstanceAs (Decidable ((y ≤ x ∧ x ≤ z) ∨ (z ≤ x ∧ x ≤ y)))

def solidityMedian (a b c : Nat) : Nat :=
  if between a b c then a else if between b a c then b else c

def leader (a b c : Nat) : Outcome :=
  if b < a ∧ c < a then .invalid
  else if a < b ∧ c < b then .yes
  else if a < c ∧ b < c then .no
  else .none

def resolve (a b c cost : Nat) : Outcome :=
  if reached a b c cost then .none
  else if a = 0 ∧ b = 0 ∧ c = 0 then .invalid
  else leader a b c

-- Independent order-statistic specification: largest of the pairwise minima.
def median (a b c : Nat) : Nat := max (min a b) (max (min a c) (min b c))

theorem median_ordered (a b c : Nat) (hab : a ≤ b) (hbc : b ≤ c) :
    median a b c = b := by
  simp [median, hab, hbc, Nat.le_trans hab hbc]

theorem median_matches (a b c : Nat) : solidityMedian a b c = median a b c := by
  unfold solidityMedian median
  -- Lean 4.36's `split` rejects the custom `between` instance once unfolded; case on it first.
  by_cases h1 : between a b c
  · simp only [h1, ↓reduceIte]; unfold between at h1; omega
  · by_cases h2 : between b a c
    · simp only [h1, h2, ↓reduceIte]; unfold between at h1 h2; omega
    · simp only [h1, h2, ↓reduceIte]; unfold between at h1 h2; omega

theorem median_permutations (a b c : Nat) :
    solidityMedian a b c = solidityMedian a c b ∧
    solidityMedian a b c = solidityMedian b a c ∧
    solidityMedian a b c = solidityMedian b c a ∧
    solidityMedian a b c = solidityMedian c a b ∧
    solidityMedian a b c = solidityMedian c b a := by
  simp only [median_matches, median]
  ac_rfl

theorem count_safe (a b c t : Nat) : count a b c t ≤ 3 := by
  unfold count hit
  split <;> split <;> split <;> omega

theorem nondecision (a b c t : Nat) : reached a b c t = true ↔ t ≤ median a b c := by
  unfold reached
  rw [decide_eq_true_iff]
  simp only [count, hit, median]
  split <;> split <;> split <;> omega

-- The game wrapper returns false before start. In the default state the
-- stored threshold is zero, so the wrapper has a distinct lifecycle guard.
theorem active_nondecision (a b c t bond : Nat) (active : bond > 0) :
    (if bond = 0 then false else reached a b c t) = true ↔ t ≤ median a b c := by
  simpa [Nat.ne_of_gt active] using nondecision a b c t

-- A cache refresh skips a write only when it already holds the median.
theorem refreshed_nondecision (a b c t cached : Nat) :
    (t ≤ (if solidityMedian a b c = cached then cached else solidityMedian a b c)) ↔
      reached a b c t = true := by
  split <;> simp_all [median_matches, nondecision]

def topTie (a b c : Nat) : Prop :=
  (a = b ∧ c ≤ a) ∨ (a = c ∧ b ≤ a) ∨ (b = c ∧ a ≤ b)

theorem at_or_below (a b c cost : Nat) (h : cost ≤ median a b c) :
    resolve a b c cost = .none := by
  simp [resolve, (nondecision a b c cost).2 h]

-- Exact labeled classification above the median. Each label is tested
-- against both competitors, and only the all-zero tie defaults to Invalid.
theorem above (a b c cost : Nat) (h : median a b c < cost) :
    (resolve a b c cost = .invalid ↔ (b < a ∧ c < a) ∨ (a = 0 ∧ b = 0 ∧ c = 0)) ∧
    (resolve a b c cost = .yes ↔ a < b ∧ c < b) ∧
    (resolve a b c cost = .no ↔ a < c ∧ b < c) ∧
    (resolve a b c cost = .none ↔ topTie a b c ∧ (a ≠ 0 ∨ b ≠ 0 ∨ c ≠ 0)) := by
  have guard : reached a b c cost = false := by
    cases hr : reached a b c cost
    · rfl
    · exact False.elim (Nat.not_le_of_lt h ((nondecision a b c cost).1 hr))
  simp only [resolve, guard, Bool.false_eq_true, ite_false, leader, topTie]
  by_cases empty : a = 0 ∧ b = 0 ∧ c = 0 <;>
    by_cases ia : b < a ∧ c < a <;>
    by_cases iy : a < b ∧ c < b <;>
    by_cases ino : a < c ∧ b < c <;>
    simp [empty, ia, iy, ino] <;> omega

theorem empty_game (cost : Nat) :
    resolve 0 0 0 cost = if cost = 0 then .none else .invalid := by
  cases cost <;> simp [resolve, reached, count, hit]

theorem at_median (a b c : Nat) : resolve a b c (solidityMedian a b c) = .none := by
  rw [median_matches]
  exact at_or_below a b c _ (Nat.le_refl _)

theorem at_threshold (a b c : Nat) : reached a b c (solidityMedian a b c) = true := by
  rw [median_matches]
  exact (nondecision a b c _).2 (Nat.le_refl _)

theorem nonzero_top_tie (a b c cost : Nat) (tie : topTie a b c)
    (nonempty : a ≠ 0 ∨ b ≠ 0 ∨ c ≠ 0) : resolve a b c cost = .none := by
  by_cases h : cost ≤ median a b c
  · exact at_or_below a b c cost h
  · exact (above a b c cost (by omega)).2.2.2.2 ⟨tie, nonempty⟩

-- All six labelings of a triple with a unique maximum. The zero-game
-- exception deliberately keeps its fixed Invalid label under relabeling.
theorem strict_permutations (a b c cost : Nat) (hab : a ≤ b) (hbc : b < c)
    (hcost : b < cost) :
    resolve a b c cost = .no ∧ resolve a c b cost = .yes ∧
    resolve b a c cost = .no ∧ resolve b c a cost = .yes ∧
    resolve c a b cost = .invalid ∧ resolve c b a cost = .invalid := by
  have hac := Nat.lt_of_le_of_lt hab hbc
  have h : solidityMedian a b c < cost := by
    simpa [median_matches, median_ordered a b c hab (Nat.le_of_lt hbc)] using hcost
  obtain ⟨p1, p2, p3, p4, p5⟩ := median_permutations a b c
  simp only [median_matches] at h p1 p2 p3 p4 p5
  exact ⟨(above a b c cost h).2.2.1.2 ⟨hac, hbc⟩,
    (above a c b cost (p1 ▸ h)).2.1.2 ⟨hac, hbc⟩,
    (above b a c cost (p2 ▸ h)).2.2.1.2 ⟨hbc, hac⟩,
    (above b c a cost (p3 ▸ h)).2.1.2 ⟨hbc, hac⟩,
    (above c a b cost (p4 ▸ h)).1.2 (.inl ⟨hac, hbc⟩),
    (above c b a cost (p5 ▸ h)).1.2 (.inl ⟨hbc, hac⟩)⟩

#print axioms median_ordered
#print axioms median_matches
#print axioms median_permutations
#print axioms count_safe
#print axioms nondecision
#print axioms active_nondecision
#print axioms refreshed_nondecision
#print axioms at_or_below
#print axioms above
#print axioms empty_game
#print axioms at_median
#print axioms at_threshold
#print axioms nonzero_top_tie
#print axioms strict_permutations

end Inv23
