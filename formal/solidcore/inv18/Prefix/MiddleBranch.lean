import FixedPrefix

set_option autoImplicit false
set_option maxHeartbeats 100000

namespace FixedPrefix

/-- Feasibility of a lot count at the price of its last lot, raised to the floor.
The value of `marginalAt 0` is immaterial because zero lots cost zero REP. -/
def PrefixFeasible (demand cap inventory floor : Nat) (marginalAt : Nat → Nat)
    (lots : Nat) : Prop :=
  lots ≤ demand ∧ lots ≤ cap ∧ lots * max (marginalAt lots) floor ≤ inventory

/-- Mathematical middle branch of `_fundedLots` at 8614a44591.
Ordinals are one-based as in `_lotAt`. The hypotheses describe the
current prefix and price ordering, including equal-price bids. -/
theorem middle_branch_greatest (lots leftLots bidLots demand cap inventory bidPrice floor : Nat)
    (marginalAt : Nat → Nat)
    (positiveBidPrice : 0 < bidPrice)
    (nodeWithinDemand : lots + leftLots + bidLots ≤ demand)
    (incoming : PrefixFeasible demand cap inventory floor marginalAt lots)
    (leftPrices : ∀ n, lots < n → n ≤ lots + leftLots → marginalAt n ≤ bidPrice)
    (ownPrices : ∀ n, lots + leftLots < n → n ≤ lots + leftLots + bidLots →
      marginalAt n = bidPrice)
    (rightPrices : ∀ n, lots + leftLots + bidLots < n → n ≤ demand →
      bidPrice ≤ marginalAt n) :
    let before := lots + leftLots
    let capacity := min cap (inventory / max bidPrice floor)
    before ≤ capacity → capacity ≤ before + bidLots →
      PrefixFeasible demand cap inventory floor marginalAt capacity ∧
        ∀ n, PrefixFeasible demand cap inventory floor marginalAt n → n ≤ capacity := by
  let before := lots + leftLots
  let capacity := min cap (inventory / max bidPrice floor)
  change before ≤ capacity → capacity ≤ before + bidLots →
    PrefixFeasible demand cap inventory floor marginalAt capacity ∧
      ∀ n, PrefixFeasible demand cap inventory floor marginalAt n → n ≤ capacity
  intro beforeLe capacityLe
  have capacityFunded :=
    (capacity_iff capacity cap inventory bidPrice floor positiveBidPrice).mp
      (Nat.le_refl capacity)
  have capacityInDemand := Nat.le_trans capacityLe nodeWithinDemand
  constructor
  · rcases Nat.eq_or_lt_of_le beforeLe with boundary | inside
    · by_cases leftEmpty : leftLots = 0
      · have atIncoming : capacity = lots := by
          rw [← boundary]
          simp [before, leftEmpty]
        rw [atIncoming]
        exact incoming
      · have leftPositive : 0 < leftLots := Nat.pos_of_ne_zero leftEmpty
        have entersLeft : lots < capacity := by
          rw [← boundary]
          exact Nat.lt_add_of_pos_right leftPositive
        have marginalLe := leftPrices capacity entersLeft (Nat.le_of_eq boundary.symm)
        have priceLe : max (marginalAt capacity) floor ≤ max bidPrice floor :=
          Nat.max_le.mpr ⟨Nat.le_trans marginalLe
            (Nat.le_max_left _ _), Nat.le_max_right _ _⟩
        exact ⟨capacityInDemand, capacityFunded.1,
          Nat.le_trans (Nat.mul_le_mul_left capacity priceLe) capacityFunded.2⟩
    · have atNode := ownPrices capacity inside capacityLe
      refine ⟨capacityInDemand, capacityFunded.1, ?_⟩
      change capacity * max (marginalAt capacity) floor ≤ inventory
      rw [atNode]
      exact capacityFunded.2
  · intro n ⟨inDemand, underCap, funded⟩
    apply Nat.le_of_not_gt
    intro aboveCapacity
    have pastBefore := Nat.lt_of_le_of_lt beforeLe aboveCapacity
    have bidLe : bidPrice ≤ marginalAt n := by
      by_cases withinNode : n ≤ before + bidLots
      · exact Nat.le_of_eq (ownPrices n pastBefore withinNode).symm
      · exact rightPrices n (Nat.lt_of_not_ge withinNode) inDemand
    have priceLe : max bidPrice floor ≤ max (marginalAt n) floor :=
      Nat.max_le.mpr ⟨Nat.le_trans bidLe (Nat.le_max_left _ _), Nat.le_max_right _ _⟩
    have nLe : n ≤ capacity :=
      (capacity_iff n cap inventory bidPrice floor positiveBidPrice).mpr
        ⟨underCap, Nat.le_trans (Nat.mul_le_mul_left n priceLe) funded⟩
    exact (Nat.not_lt_of_ge nLe) aboveCapacity

end FixedPrefix

#print axioms FixedPrefix.middle_branch_greatest
