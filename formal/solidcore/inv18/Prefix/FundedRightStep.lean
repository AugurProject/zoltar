import Init.Data.Nat.Div.Lemmas
import Init.Data.Nat.MinMax
import Init.Data.List.Lemmas

set_option autoImplicit false
set_option maxHeartbeats 100000

namespace FixedPrefix

def lotSum (bidLots : Nat → Nat) (bids : List Nat) : Nat :=
  (bids.map bidLots).sum

-- The suffix can be nonempty after a previous left descent. Cursor 0
-- is represented by an empty inorder list, just like any empty subtree.
structure Accumulator
    (inorder : Nat → List Nat) (bidLots limit : Nat → Nat)
    (book accepted suffix : List Nat)
    (id lots cap inventory floor price : Nat) : Prop where
  split : book = accepted ++ inorder id ++ suffix
  lotsExact : lots = lotSum bidLots accepted
  floorBound : floor ≤ price
  limitsBound : ∀ bid ∈ accepted, limit bid ≤ price
  raiseBound : lots ≤ cap
  affordable : lots * price ≤ inventory

-- _fundedLots, right descent at 8614a44591, lines 401–407.
-- Tree content/order and the cached left lot sum are source-model premises.
theorem funded_right_step
    (inorder : Nat → List Nat) (bidLots limit : Nat → Nat)
    (book accepted suffix : List Nat)
    (id leftId rightId lots leftLots cap inventory floor : Nat)
    (bookSplit : book = accepted ++ inorder id ++ suffix)
    (nodeSplit : inorder id = inorder leftId ++ [id] ++ inorder rightId)
    (lotsExact : lots = lotSum bidLots accepted)
    (leftExact : leftLots = lotSum bidLots (inorder leftId))
    (ordered : ∀ bid ∈ accepted ++ inorder leftId, limit bid ≤ limit id)
    (positiveMarginal : 0 < limit id)
    (advance : (lots + leftLots) + bidLots id <
      min cap (inventory / max (limit id) floor)) :
    Accumulator inorder bidLots limit book ((accepted ++ inorder leftId) ++ [id])
      suffix rightId ((lots + leftLots) + bidLots id)
      cap inventory floor (max (limit id) floor) := by
  have withinCapacity := Nat.le_min.mp (Nat.le_of_lt advance)
  have positivePrice : 0 < max (limit id) floor :=
    Nat.lt_of_lt_of_le positiveMarginal (Nat.le_max_left _ _)
  refine ⟨?_, ?_, Nat.le_max_right _ _, ?_, withinCapacity.1,
    (Nat.le_div_iff_mul_le positivePrice).mp withinCapacity.2⟩
  · simpa only [nodeSplit, List.append_assoc] using bookSplit
  · simp only [lotSum, List.map_append, List.sum_append_nat, List.map_cons,
      List.map_nil, List.sum_cons, List.sum_nil, Nat.add_zero] at lotsExact leftExact ⊢
    rw [lotsExact, leftExact]
  · intro bid member
    rcases List.mem_append.mp member with earlier | current
    · exact Nat.le_trans (ordered bid earlier) (Nat.le_max_left _ _)
    · have eq : bid = id := List.mem_singleton.mp current
      exact eq ▸ Nat.le_max_left _ _

end FixedPrefix

#print axioms FixedPrefix.funded_right_step
