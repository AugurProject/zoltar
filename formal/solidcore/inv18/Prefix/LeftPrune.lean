import Init.Data.Nat.Div.Lemmas
import Init.Data.Nat.MinMax

set_option autoImplicit false
set_option maxHeartbeats 100000

namespace FixedPrefix

-- priceAt uses one-based lot ordinals, as in _lotAt.
-- offset counts prior lots, and leftLots and subtreeLots are lot cardinalities.
theorem current_or_right_infeasible
    (offset leftLots subtreeLots cap inventory floor : Nat)
    (priceAt : Nat → Nat)
    (sorted : ∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ offset + subtreeLots →
      priceAt i ≤ priceAt j) :
    let before := offset + leftLots
    let current := priceAt (before + 1)
    0 < current →
    min cap (inventory / max current floor) < before →
    ∀ prefixLots : Nat, before < prefixLots → prefixLots ≤ offset + subtreeLots →
      ¬ (prefixLots ≤ cap ∧ prefixLots * max (priceAt prefixLots) floor ≤ inventory) := by
  dsimp only
  intro positiveCurrent branch prefixLots extendsBefore withinSubtree feasible
  have currentPriceOrder := sorted
    (Nat.zero_lt_succ (offset + leftLots)) (Nat.succ_le_of_lt extendsBefore) withinSubtree
  have effectivePriceOrder :
      max (priceAt (offset + leftLots + 1)) floor ≤ max (priceAt prefixLots) floor :=
    Nat.max_le.mpr ⟨Nat.le_trans currentPriceOrder (Nat.le_max_left _ _),
      Nat.le_max_right _ _⟩
  have positiveEffectivePrice : 0 < max (priceAt (offset + leftLots + 1)) floor :=
    Nat.lt_of_lt_of_le positiveCurrent (Nat.le_max_left _ _)
  have fitsAtCurrentPrice :=
    Nat.le_trans (Nat.mul_le_mul_left prefixLots effectivePriceOrder) feasible.2
  -- This is the affordability direction of FixedPrefix.capacity_iff.
  have withinCapacity :
      prefixLots ≤ min cap (inventory / max (priceAt (offset + leftLots + 1)) floor) :=
    Nat.le_min.mpr ⟨feasible.1, (Nat.le_div_iff_mul_le positiveEffectivePrice).mpr fitsAtCurrentPrice⟩
  exact Nat.not_lt_of_ge withinCapacity (Nat.lt_trans branch extendsBefore)

end FixedPrefix

#print axioms FixedPrefix.current_or_right_infeasible
