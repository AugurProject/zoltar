import LeftPrune
import MiddleBranch
import FundedRightStep

set_option autoImplicit false
set_option maxHeartbeats 150000
set_option warningAsError true

namespace FixedPrefix

inductive BidTree where
  | empty
  | node (id : Nat) (left right : BidTree)

def BidTree.cursor : BidTree → Nat
  | .empty => 0
  | .node id _ _ => id

/-- The cursor's inorder contents and cached lot count agree with the tree.
The empty cursor has no bids and its cached count is zero. -/
def BidTree.Valid (inorder : Nat → List Nat) (bidLots limit cachedLots : Nat → Nat) :
    BidTree → Prop
  | .empty => inorder 0 = [] ∧ cachedLots 0 = 0
  | .node id left right =>
      id ≠ 0 ∧ 0 < bidLots id ∧ 0 < limit id ∧
      inorder id = inorder left.cursor ++ [id] ++ inorder right.cursor ∧
      cachedLots id = lotSum bidLots (inorder id) ∧
      left.Valid inorder bidLots limit cachedLots ∧
      right.Valid inorder bidLots limit cachedLots

/-- Natural-number model of the three branches of `_fundedLots` at 8614a44591. -/
def BidTree.funded (bidLots limit cachedLots : Nat → Nat) (cap inventory floor : Nat) :
    BidTree → Nat → Nat
  | .empty, lots => lots
  | .node id left right, lots =>
      let before := lots + cachedLots left.cursor
      let capacity := min cap (inventory / max (limit id) floor)
      if capacity < before then left.funded bidLots limit cachedLots cap inventory floor lots
      else if capacity ≤ before + bidLots id then capacity
      else right.funded bidLots limit cachedLots cap inventory floor (before + bidLots id)

/-- One-based marginal prices agree with the lot intervals of the inorder book. -/
def OrdinalPrices (book : List Nat) (bidLots limit priceAt : Nat → Nat) : Prop :=
  ∀ (earlier later : List Nat) (id n : Nat), book = earlier ++ id :: later →
    lotSum bidLots earlier < n → n ≤ lotSum bidLots earlier + bidLots id →
    priceAt n = limit id

private theorem lotSum_append (bidLots : Nat → Nat) (a b : List Nat) :
    lotSum bidLots (a ++ b) = lotSum bidLots a + lotSum bidLots b := by
  simp [lotSum]

private theorem lotSum_cons (bidLots : Nat → Nat) (id : Nat) (tail : List Nat) :
    lotSum bidLots (id :: tail) = bidLots id + lotSum bidLots tail := by
  simp [lotSum]

private theorem cache_eq {inorder : Nat → List Nat} {bidLots limit cachedLots : Nat → Nat}
    (tree : BidTree) (valid : tree.Valid inorder bidLots limit cachedLots) :
    cachedLots tree.cursor = lotSum bidLots (inorder tree.cursor) := by
  cases tree with
  | empty => simp [BidTree.cursor, valid.1, valid.2, lotSum]
  | node => exact valid.2.2.2.2.1

private theorem positive_lots_of_mem
    {inorder : Nat → List Nat} {bidLots limit cachedLots : Nat → Nat}
    (tree : BidTree) (valid : tree.Valid inorder bidLots limit cachedLots)
    (bid : Nat) (member : bid ∈ inorder tree.cursor) : 0 < bidLots bid := by
  induction tree with
  | empty => simp [BidTree.cursor, valid.1] at member
  | node id left right leftIH rightIH =>
      rcases valid with ⟨_, positive, _, nodeSplit, _, leftValid, rightValid⟩
      change bid ∈ inorder id at member
      rw [nodeSplit, List.mem_append, List.mem_append, List.mem_singleton] at member
      rcases member with (inLeft | rfl) | inRight
      · exact leftIH leftValid inLeft
      · exact positive
      · exact rightIH rightValid inRight

/-- The suffix invariant excludes every feasible ordinal beyond the active
subtree. It accounts for branches discarded by earlier left descents. -/
private theorem funded_greatest_from
    (inorder : Nat → List Nat) (bidLots limit cachedLots priceAt : Nat → Nat)
    (book : List Nat) (cap inventory floor : Nat)
    (prices : OrdinalPrices book bidLots limit priceAt)
    (positiveLots : ∀ bid ∈ book, 0 < bidLots bid)
    (sorted : ∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ lotSum bidLots book → priceAt i ≤ priceAt j)
    (tree : BidTree) (valid : tree.Valid inorder bidLots limit cachedLots)
    (accepted suffix : List Nat) (lots : Nat)
    (split : book = accepted ++ inorder tree.cursor ++ suffix)
    (lotsExact : lots = lotSum bidLots accepted)
    (incoming : PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt lots)
    (suffixExcluded : ∀ n, lots + lotSum bidLots (inorder tree.cursor) < n →
      ¬ PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt n) :
    let result := tree.funded bidLots limit cachedLots cap inventory floor lots
    PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt result ∧
      ∀ n, PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt n → n ≤ result := by
  induction tree generalizing accepted suffix lots with
  | empty =>
      simp only [BidTree.funded]
      refine ⟨incoming, fun n feasible => Nat.le_of_not_gt fun above => ?_⟩
      exact suffixExcluded n (by simpa [BidTree.cursor, valid.1, lotSum] using above) feasible
  | node id left right leftIH rightIH =>
      rcases valid with ⟨_, bidPositive, pricePositive, nodeSplit, _, leftValid, rightValid⟩
      let earlier := accepted ++ inorder left.cursor
      let later := inorder right.cursor ++ suffix
      let before := lots + cachedLots left.cursor
      let capacity := min cap (inventory / max (limit id) floor)
      have leftExact := cache_eq left leftValid
      have bookAtNode : book = earlier ++ id :: later := by
        simpa [earlier, later, BidTree.cursor, nodeSplit, List.append_assoc] using split
      have beforeExact : lotSum bidLots earlier = before := by
        rw [lotSum_append, ← lotsExact, ← leftExact]
      have demandExact : lotSum bidLots book = before + bidLots id + lotSum bidLots later := by
        rw [bookAtNode, lotSum_append, lotSum_cons, beforeExact]
        omega
      have nodeWithinDemand : before + bidLots id ≤ lotSum bidLots book := by omega
      have ownPrices : ∀ n, before < n → n ≤ before + bidLots id → priceAt n = limit id := by
        intro n lower upper
        exact prices earlier later id n bookAtNode (by rwa [beforeExact]) (by rwa [beforeExact])
      have firstPrice : priceAt (before + 1) = limit id :=
        ownPrices _ (by omega) (by omega)
      have lastPrice : priceAt (before + bidLots id) = limit id :=
        ownPrices _ (by omega) (Nat.le_refl _)
      change
        PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt
          (if capacity < before then left.funded bidLots limit cachedLots cap inventory floor lots
           else if capacity ≤ before + bidLots id then capacity
           else right.funded bidLots limit cachedLots cap inventory floor (before + bidLots id)) ∧
        ∀ n, PrefixFeasible (lotSum bidLots book) cap inventory floor priceAt n →
          n ≤ (if capacity < before then left.funded bidLots limit cachedLots cap inventory floor lots
               else if capacity ≤ before + bidLots id then capacity
               else right.funded bidLots limit cachedLots cap inventory floor (before + bidLots id))
      by_cases prune : capacity < before
      · simp only [ite_eq_left prune]
        apply leftIH leftValid accepted (id :: later) lots
        · simpa [earlier, List.append_assoc] using bookAtNode
        · exact lotsExact
        · exact incoming
        · intro n above feasible
          have pastBefore : before < n := by simpa [before, leftExact] using above
          have offsetLe : lots ≤ lotSum bidLots book := incoming.1
          have endEq : lots + (lotSum bidLots book - lots) = lotSum bidLots book := by omega
          have sortedToEnd : ∀ {i j : Nat}, 0 < i → i ≤ j →
              j ≤ lots + (lotSum bidLots book - lots) → priceAt i ≤ priceAt j := by
            intro i j positive order bound
            exact sorted positive order (by simpa only [endEq] using bound)
          have pruned := current_or_right_infeasible lots (cachedLots left.cursor)
            (lotSum bidLots book - lots) cap inventory floor priceAt sortedToEnd
          change 0 < priceAt (before + 1) →
            min cap (inventory / max (priceAt (before + 1)) floor) < before → _ at pruned
          rw [firstPrice] at pruned
          exact pruned pricePositive prune n pastBefore
            (by simpa only [endEq] using feasible.1) feasible.2
      · simp only [ite_eq_right prune]
        by_cases middle : capacity ≤ before + bidLots id
        · simp only [ite_eq_left middle]
          apply middle_branch_greatest lots (cachedLots left.cursor) (bidLots id)
            (lotSum bidLots book) cap inventory (limit id) floor priceAt pricePositive
            nodeWithinDemand incoming
          · intro n afterLots withinLeft
            rw [← firstPrice]
            exact sorted (by omega) (by omega) (by omega)
          · exact ownPrices
          · intro n afterNode inDemand
            rw [← lastPrice]
            exact sorted (by omega) (by omega) inDemand
          · exact Nat.le_of_not_gt prune
          · exact middle
        · simp only [ite_eq_right middle]
          have ordered : ∀ bid ∈ earlier, limit bid ≤ limit id := by
            intro bid member
            obtain ⟨prior, rest, eq⟩ := List.append_of_mem member
            have atBid : book = prior ++ bid :: (rest ++ id :: later) := by
              rw [bookAtNode, eq, List.append_assoc]
              rfl
            have lengthEq : before = lotSum bidLots prior + bidLots bid + lotSum bidLots rest := by
              rw [← beforeExact, eq, lotSum_append, lotSum_cons, Nat.add_assoc]
            have positive := positiveLots bid (bookAtNode ▸ List.mem_append_left _ member)
            have bidPrice := prices prior (rest ++ id :: later) bid
              (lotSum bidLots prior + 1) atBid (by omega) (by omega)
            rw [← bidPrice, ← firstPrice]
            exact sorted (by omega) (by omega) (by omega)
          have step := funded_right_step inorder bidLots limit book accepted suffix
            id left.cursor right.cursor lots (cachedLots left.cursor) cap inventory floor
            split nodeSplit lotsExact leftExact ordered pricePositive (Nat.lt_of_not_ge middle)
          apply rightIH rightValid (earlier ++ [id]) suffix (before + bidLots id)
            step.split step.lotsExact
          · exact ⟨nodeWithinDemand, step.raiseBound, by rw [lastPrice]; exact step.affordable⟩
          · intro n beyond
            apply suffixExcluded n
            change lots + lotSum bidLots (inorder id) < n
            rw [nodeSplit, lotSum_append, lotSum_append, ← leftExact]
            change lots + (cachedLots left.cursor + bidLots id + _) < n
            simpa only [before, Nat.add_assoc] using beyond


/-- Starting at the root with zero accepted lots returns a feasible prefix
that is at least as long as every feasible prefix of the inorder book. -/
theorem funded_greatest
    (inorder : Nat → List Nat) (bidLots limit cachedLots priceAt : Nat → Nat)
    (root : BidTree) (cap inventory floor : Nat)
    (valid : root.Valid inorder bidLots limit cachedLots)
    (prices : OrdinalPrices (inorder root.cursor) bidLots limit priceAt)
    (sorted : ∀ {i j : Nat}, 0 < i → i ≤ j → j ≤ lotSum bidLots (inorder root.cursor) →
      priceAt i ≤ priceAt j) :
    let result := root.funded bidLots limit cachedLots cap inventory floor 0
    PrefixFeasible (lotSum bidLots (inorder root.cursor)) cap inventory floor priceAt result ∧
      ∀ n, PrefixFeasible (lotSum bidLots (inorder root.cursor)) cap inventory floor priceAt n →
        n ≤ result := by
  apply funded_greatest_from inorder bidLots limit cachedLots priceAt
    (inorder root.cursor) cap inventory floor prices (positive_lots_of_mem root valid)
    sorted root valid [] [] 0
  · simp
  · rfl
  · simp [PrefixFeasible]
  · intro n beyond feasible
    exact (Nat.not_lt_of_ge feasible.1) (by simpa using beyond)

end FixedPrefix

#print axioms FixedPrefix.funded_greatest
