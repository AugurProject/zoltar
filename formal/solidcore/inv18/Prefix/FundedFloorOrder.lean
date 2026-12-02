import GreatestPrefix

set_option autoImplicit false
set_option maxHeartbeats 150000
set_option warningAsError true

namespace FixedPrefix

private theorem feasible_at_lower_floor
    {demand cap inventory low high lots : Nat} {priceAt : Nat → Nat}
    (floorOrder : low ≤ high)
    (feasible : PrefixFeasible demand cap inventory high priceAt lots) :
    PrefixFeasible demand cap inventory low priceAt lots := by
  have priceOrder : max (priceAt lots) low ≤ max (priceAt lots) high :=
    Nat.max_le.mpr ⟨Nat.le_max_left _ _, Nat.le_trans floorOrder (Nat.le_max_right _ _)⟩
  exact ⟨feasible.1, feasible.2.1,
    Nat.le_trans (Nat.mul_le_mul_left lots priceOrder) feasible.2.2⟩

/-- Raising only the floor cannot increase the funded lots returned on the same book. -/
theorem funded_floor_antitone
    (inorder : Nat → List Nat) (bidLots limit cachedLots priceAt : Nat → Nat)
    (root : BidTree) (cap inventory low high : Nat)
    (valid : root.Valid inorder bidLots limit cachedLots)
    (prices : OrdinalPrices (inorder root.cursor) bidLots limit priceAt)
    (sorted : ∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ lotSum bidLots (inorder root.cursor) →
      priceAt i ≤ priceAt j)
    (floorOrder : low ≤ high) :
    root.funded bidLots limit cachedLots cap inventory high 0 ≤
      root.funded bidLots limit cachedLots cap inventory low 0 := by
  have highGreatest :=
    funded_greatest inorder bidLots limit cachedLots priceAt root cap inventory high
      valid prices sorted
  have lowGreatest :=
    funded_greatest inorder bidLots limit cachedLots priceAt root cap inventory low
      valid prices sorted
  exact lowGreatest.2 _ (feasible_at_lower_floor floorOrder highGreatest.1)

/-- A zero fill at the lower floor stays zero when the floor increases. -/
theorem funded_zero_at_higher_floor
    (inorder : Nat → List Nat) (bidLots limit cachedLots priceAt : Nat → Nat)
    (root : BidTree) (cap inventory low high : Nat)
    (valid : root.Valid inorder bidLots limit cachedLots)
    (prices : OrdinalPrices (inorder root.cursor) bidLots limit priceAt)
    (sorted : ∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ lotSum bidLots (inorder root.cursor) →
      priceAt i ≤ priceAt j)
    (floorOrder : low ≤ high)
    (lowZero : root.funded bidLots limit cachedLots cap inventory low 0 = 0) :
    root.funded bidLots limit cachedLots cap inventory high 0 = 0 := by
  apply Nat.eq_zero_of_le_zero
  calc
    root.funded bidLots limit cachedLots cap inventory high 0
        ≤ root.funded bidLots limit cachedLots cap inventory low 0 :=
          funded_floor_antitone inorder bidLots limit cachedLots priceAt root cap inventory
            low high valid prices sorted floorOrder
    _ = 0 := lowZero

end FixedPrefix

#print axioms FixedPrefix.funded_floor_antitone
#print axioms FixedPrefix.funded_zero_at_higher_floor
