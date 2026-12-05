import Lean

namespace Inv67.OriginIndex

abbrev S : Nat := 1000000000

structure Book where
  cash : Nat
  weight : Nat
  remainder : Nat

def Exact (b : Book) : Prop := b.weight + b.remainder = b.cash*S ∧ b.remainder < S

def net (b : Book) := b.cash*S - b.remainder

def carry (cash weight residue : Nat) : Book :=
  ⟨cash - residue/S, weight, residue%S⟩

private theorem carry_exact {c w r : Nat} (h : w+r=c*S) : Exact (carry c w r) := by
  have split := Nat.div_add_mod r S
  simp only [Nat.mul_comm S] at split
  have bound : r/S ≤ c := by unfold S at *; omega
  unfold Exact carry
  simp only [Nat.sub_mul]
  constructor <;> unfold S at * <;> omega

def value (b : Book) (u : Nat) := u * net b / b.weight

private theorem price_one {b : Book} (h : Exact b) (hw : 0 < b.weight) (u : Nat) :
    value b u = u := by
  have same : net b = b.weight := by unfold net; have := h.1; omega
  simp [value,same,Nat.mul_div_cancel _ hw]

-- Successful positive-quantity existing-book mint charges the ceiling of the old
-- index times the credited units. An empty book mints the scaled cash in units.
def mint (b : Book) (d credited : Nat) :=
  let charged := (credited*net b + (b.weight-1))/b.weight
  carry (b.cash+d) (b.weight+credited)
    (b.remainder + (if b.weight = 0 then 0 else d*S-charged))

theorem mint_exact {b : Book} (h : Exact b) (d credited : Nat)
    (empty : b.weight = 0 → credited = d*S) (cap : credited ≤ d*S) :
    Exact (mint b d credited) := by
  apply carry_exact
  have old := h.1
  rw [Nat.add_mul]
  by_cases zero : b.weight = 0
  · simp [zero, empty zero] at *; omega
  · have hw : 0 < b.weight := by omega
    have same : net b = b.weight := by unfold net; omega
    have div : (credited*b.weight+(b.weight-1))/b.weight = credited := by
      rw [Nat.mul_comm credited, Nat.add_comm, Nat.add_mul_div_left _ _ hw]
      rw [Nat.div_eq_of_lt (by omega : b.weight-1 < b.weight)]
      omega
    simp [zero,same,div]
    omega

def charge (b : Book) (u : Nat) :=
  carry b.cash (b.weight-u) (b.remainder+value b u)

theorem charge_exact {b : Book} (h : Exact b) (u : Nat) (cap : u ≤ b.weight) :
    Exact (charge b u) := by
  apply carry_exact
  have old := h.1
  by_cases hw : 0 < b.weight
  · rw [price_one h hw]; omega
  · have hu : u = 0 := by omega
    simp [hu,value,old]

def release (b : Book) (u : Nat) :=
  if u = b.weight then ⟨0,0,0⟩ else
    carry (b.cash-value b u/S) (b.weight-u) (b.remainder+value b u%S)

theorem release_exact {b : Book} (h : Exact b) (u : Nat) (cap : u ≤ b.weight) :
    Exact (release b u) := by
  unfold release
  split
  · constructor <;> decide
  · rename_i ne
    apply carry_exact
    have old := h.1
    have hw : 0 < b.weight := by omega
    rw [price_one h hw,Nat.sub_mul]
    have split := Nat.div_add_mod u S
    unfold S at *
    omega

-- The one-to-one target requires exactly the book's existing cash at an exact
-- index. Positive repairs require a strict deficit.
theorem required_cash {b : Book} (h : Exact b) :
    (b.weight + b.remainder + (S-1))/S = b.cash := by
  rw [h.1,Nat.mul_comm b.cash,Nat.add_comm, Nat.add_mul_div_left _ _ (by decide : 0 < S)]
  rw [show (S-1)/S = 0 by decide,Nat.zero_add]

inductive OpenHistory : Book → Prop where
  | create : OpenHistory ⟨0,0,0⟩
  | mint {b} : OpenHistory b → (d u : Nat) → (b.weight = 0 → u = d*S) →
      u ≤ d*S → OpenHistory (OriginIndex.mint b d u)
  | fee {b} : OpenHistory b → (u : Nat) → u ≤ b.weight → OpenHistory (charge b u)
  | release {b} : OpenHistory b → (u : Nat) → u ≤ b.weight → OpenHistory (OriginIndex.release b u)
  | repair {b} : OpenHistory b → (d : Nat) → b.cash < (b.weight+b.remainder+(S-1))/S →
      OpenHistory {b with cash := b.cash+d}

theorem reachable_exact {b} (run : OpenHistory b) : Exact b := by
  induction run with
  | create => constructor <;> decide
  | mint _ d u empty cap ih => exact mint_exact ih d u empty cap
  | fee _ u cap ih => exact charge_exact ih u cap
  | release _ u cap ih => exact release_exact ih u cap
  | repair _ _ deficit ih => rw [required_cash ih] at deficit; omega

theorem passive_cut_exact {b} (run : OpenHistory b) (positive : 0 < b.weight) (u : Nat) :
    value b u = u := price_one (reachable_exact run) positive u

#print axioms reachable_exact
#print axioms passive_cut_exact
end Inv67.OriginIndex
