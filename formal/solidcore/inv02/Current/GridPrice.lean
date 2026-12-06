import Inv02Grid

namespace Inv02.Current

def wordLimit : Nat := 2 ^ 256

/-- Full-precision mulDiv floors the quotient and requires it to fit one word. -/
def mulDiv (x y d : Nat) : Option Nat :=
  if d = 0 ∨ wordLimit ≤ x * y / d then none else some (x * y / d)

def maximumPrice (rep commitment multiplier : Nat) : Option Nat := do
  if commitment = 0 then return wordLimit - 1
  let base ← mulDiv rep 10000 multiplier
  mulDiv base (10^18) commitment

/-- Representability of the larger intermediate and the common price suffices
for both successful returns. Products inside mulDiv have full precision. -/
theorem grid_price (r k m n : Nat) (kp : 0 < k) (mp : 0 < m) (np : 0 < n)
    (grid : m / m.gcd 10000 ∣ r)
    (baseFits : (n * r) * 10000 / m < wordLimit)
    (priceFits : price r k m < wordLimit) :
    maximumPrice r k m = some (price r k m) ∧
    maximumPrice (n*r) (n*k) m = some (price r k m) := by
  have oneLe : r ≤ n * r := by simpa using Nat.mul_le_mul_right r np
  have baseOne := Nat.lt_of_le_of_lt (Nat.div_le_div_right (Nat.mul_le_mul_right 10000 oneLe)) baseFits
  have scaledPrice := scaled r k m n mp np grid
  have positive := Nat.mul_pos np kp
  have success (x y : Nat) (yp : 0 < y) (base : x * 10000 / m < wordLimit)
      (fits : price x y m < wordLimit) : maximumPrice x y m = some (price x y m) := by
    have step {a b d : Nat} (hd : 0 < d) (hf : a * b / d < wordLimit) :
        mulDiv a b d = some (a * b / d) :=
      ite_eq_right (not_or_intro (Nat.ne_of_gt hd) (Nat.not_le_of_lt hf))
    simp only [maximumPrice, ite_eq_right (Nat.ne_of_gt yp), step mp base, Bind.bind, Option.bind]
    exact step yp fits
  exact ⟨success r k kp baseOne priceFits,
    (success (n*r) (n*k) positive baseFits (by rw [scaledPrice]; exact priceFits)).trans (congrArg some scaledPrice)⟩

def maxAttoRep : Nat := 11_000_000 * 10^18

def winnerLots (before bidLots filled : Nat) : Nat :=
  min (before + bidLots) filled - min before filled

/-- A positive bid fill draws from a successfully finalized, capped inventory.
Both full-precision quotients fit for one lot and for the bid's winning lots. -/
theorem funded_winner_grid_price (r k m before bidLots filled inventory : Nat)
    (kp : 0 < k) (mp : 0 < m) (grid : m / m.gcd 10000 ∣ r)
    (winner : 0 < winnerLots before bidLots filled)
    (sold : filled * r ≤ inventory) (cap : inventory ≤ maxAttoRep) :
    maximumPrice r k m = some (price r k m) ∧
    maximumPrice (winnerLots before bidLots filled * r) (winnerLots before bidLots filled * k) m =
      some (price r k m) := by
  let n := winnerLots before bidLots filled
  have lotsBound : n ≤ filled :=
    Nat.le_trans (Nat.sub_le ..) (Nat.min_le_right ..)
  have repBound : n * r ≤ maxAttoRep :=
    Nat.le_trans (Nat.mul_le_mul_right r lotsBound) (Nat.le_trans sold cap)
  have baseBound : (n * r) * 10000 / m ≤ maxAttoRep * 10000 :=
    Nat.le_trans (Nat.div_le_self ..) (Nat.mul_le_mul_right 10000 repBound)
  have scaledPriceBound : price (n * r) (n * k) m ≤ maxAttoRep * 10000 * 10^18 :=
    Nat.le_trans (Nat.div_le_self ..) (Nat.mul_le_mul_right (10^18) baseBound)
  have priceBound : price r k m ≤ maxAttoRep * 10000 * 10^18 := by
    rwa [scaled r k m n mp winner grid] at scaledPriceBound
  exact grid_price r k m n kp mp winner grid
    (Nat.lt_of_le_of_lt baseBound (by decide)) (Nat.lt_of_le_of_lt priceBound (by decide))

def ceilDiv (x y : Nat) := (x + y - 1) / y

def requiredRep (k p m h : Nat) :=
  ceilDiv (ceilDiv (ceilDiv (k*p) (10^18) * m) 10000 * h) 10000

theorem voluntary_target :
    requiredRep 1 (10^18) 20000 10000 = 2 ∧ requiredRep 2 (10^18) 20000 10000 = 4 ∧
    requiredRep 1 (10^18) 20000 11000 = 3 ∧ requiredRep 2 (10^18) 20000 11000 = 5 := by decide

/-- At the same price and multiplier, a voluntary target makes the backing
required by two lots together strictly smaller than two single-lot quotes. -/
theorem voluntary_target_subadditive :
    requiredRep 2 (10^18) 20000 11000 < 2 * requiredRep 1 (10^18) 20000 11000 := by
  obtain ⟨_, _, single, double⟩ := voluntary_target
  rw [single, double]
  decide

end Inv02.Current

#print axioms Inv02.Current.grid_price
/-- info: 'Inv02.Current.funded_winner_grid_price' depends on axioms: [propext, Quot.sound] -/
#guard_msgs in
#print axioms Inv02.Current.funded_winner_grid_price
#print axioms Inv02.Current.voluntary_target
#print axioms Inv02.Current.voluntary_target_subadditive
