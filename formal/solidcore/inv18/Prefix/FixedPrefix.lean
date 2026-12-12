import Init.Data.Nat.Div.Lemmas
import Init.Data.Nat.MinMax

set_option autoImplicit false
set_option maxHeartbeats 100000

namespace FixedPrefix

-- _fundedLots uses floor division at the fixed prefix's marginal bid.
theorem capacity_iff (lots cap inventory marginal floor : Nat)
    (positiveMarginal : 0 < marginal) :
    lots ≤ min cap (inventory / max marginal floor) ↔
      lots ≤ cap ∧ lots * max marginal floor ≤ inventory := by
  have positivePrice : 0 < max marginal floor :=
    Nat.lt_of_lt_of_le positiveMarginal (Nat.le_max_left _ _)
  rw [Nat.le_min, Nat.le_div_iff_mul_le positivePrice]

-- Strict inventory failure persists when only the floor is raised.
theorem inventory_failure_persists (lots inventory marginal low high : Nat)
    (floorOrder : low ≤ high)
    (unfundable : inventory < lots * max marginal low) :
    inventory < lots * max marginal high := by
  have priceOrder : max marginal low ≤ max marginal high :=
    Nat.max_le.mpr ⟨Nat.le_max_left _ _,
      Nat.le_trans floorOrder (Nat.le_max_right _ _)⟩
  exact Nat.lt_of_lt_of_le unfundable (Nat.mul_le_mul_left lots priceOrder)

end FixedPrefix


#print axioms FixedPrefix.capacity_iff
#print axioms FixedPrefix.inventory_failure_persists
