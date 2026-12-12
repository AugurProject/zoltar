import Path

namespace Inv09

structure Leaf where
  id : Nat
  price : Nat
  commitment : Nat
  retainedCommitment : Nat

def Leaf.weight (retained : Bool) (leaf : Leaf) : Nat :=
  if retained then leaf.retainedCommitment else leaf.commitment

def Leaf.eligible (price : Nat) (retained : Bool) (leaf : Leaf) : Nat :=
  if price ≤ leaf.price then leaf.weight retained else 0

/-- A nonzero root is a leaf or an internal node with two nonzero children.
An absent root models cursor zero separately. -/
inductive Tree where
  | leaf (entry : Leaf)
  | branch (left right : Tree)

def Tree.leaves : Tree → List Leaf
  | .leaf entry => [entry]
  | .branch left right => left.leaves ++ right.leaves

-- The cached fields in _refresh, including the two endpoints of the price range.
def Tree.minPrice : Tree → Nat
  | .leaf entry => entry.price
  | .branch left _ => left.minPrice

def Tree.maxPrice : Tree → Nat
  | .leaf entry => entry.price
  | .branch _ right => right.maxPrice

def Tree.weight (retained : Bool) : Tree → Nat
  | .leaf entry => entry.weight retained
  | .branch left right => left.weight retained + right.weight retained

def Tree.Ordered : Tree → Prop
  | .leaf _ => True
  | .branch left right =>
    left.Ordered ∧ right.Ordered ∧ left.maxPrice ≤ right.minPrice

/-- Models _eligibleAmount with a zero initial accumulator. An entire accepted
right subtree is added before continuing on the left. -/
def Tree.eligibleAmount (price : Nat) (retained : Bool) (tree : Tree) : Nat :=
  if retained && tree.weight retained == 0 then 0
  else if price ≤ tree.minPrice then tree.weight retained
  else if tree.maxPrice < price then 0
  else match tree with
    | .leaf _ => 0
    | .branch left right =>
      if right.minPrice < price then right.eligibleAmount price retained
      else right.weight retained + left.eligibleAmount price retained

def eligibleSum (price : Nat) (retained : Bool) (leaves : List Leaf) : Nat :=
  (leaves.map (Leaf.eligible price retained)).sum

private theorem Tree.min_le_max {tree : Tree} (ordered : tree.Ordered) :
    tree.minPrice ≤ tree.maxPrice := by
  induction tree with
  | leaf _ => exact Nat.le_refl _
  | branch left right leftIH rightIH =>
    obtain ⟨hl, hr, split⟩ := ordered
    exact Nat.le_trans (leftIH hl) (Nat.le_trans split (rightIH hr))

private theorem Tree.priceBounds {tree : Tree} (ordered : tree.Ordered)
    {entry : Leaf} (member : entry ∈ tree.leaves) :
    tree.minPrice ≤ entry.price ∧ entry.price ≤ tree.maxPrice := by
  induction tree with
  | leaf leaf =>
    have same : entry = leaf := by simpa [leaves] using member
    subst entry
    exact ⟨Nat.le_refl _, Nat.le_refl _⟩
  | branch left right leftIH rightIH =>
    obtain ⟨hl, hr, split⟩ := ordered
    rcases List.mem_append.mp member with member | member
    · obtain ⟨lo, hi⟩ := leftIH hl member
      exact ⟨lo, Nat.le_trans hi (Nat.le_trans split (min_le_max hr))⟩
    · obtain ⟨lo, hi⟩ := rightIH hr member
      exact ⟨Nat.le_trans (min_le_max (tree := left) hl) (Nat.le_trans split lo), hi⟩

theorem eligibleSum_append (price : Nat) (retained : Bool) (a b : List Leaf) :
    eligibleSum price retained (a ++ b) =
      eligibleSum price retained a + eligibleSum price retained b := by
  simp [eligibleSum]

private theorem Tree.weight_eq_sum (tree : Tree) (retained : Bool) :
    tree.weight retained = (tree.leaves.map (Leaf.weight retained)).sum := by
  induction tree with
  | leaf _ => simp [weight, leaves]
  | branch left right leftIH rightIH => simp [weight, leaves, leftIH, rightIH]

private theorem Tree.allEligible {tree : Tree} (ordered : tree.Ordered)
    {price : Nat} (accepted : price ≤ tree.minPrice) (retained : Bool) :
    eligibleSum price retained tree.leaves = tree.weight retained := by
  rw [weight_eq_sum]
  unfold eligibleSum
  congr 1
  apply List.map_congr_left
  intro entry member
  exact ite_eq_left (Nat.le_trans accepted (priceBounds ordered member).1)

private theorem Tree.noneEligible {tree : Tree} (ordered : tree.Ordered)
    {price : Nat} (rejected : tree.maxPrice < price) (retained : Bool) :
    eligibleSum price retained tree.leaves = 0 := by
  have zero : tree.leaves.map (Leaf.eligible price retained) = tree.leaves.map (fun _ => 0) := by
    apply List.map_congr_left
    intro entry member
    exact ite_eq_right (Nat.not_le_of_lt (Nat.lt_of_le_of_lt (priceBounds ordered member).2 rejected))
  unfold eligibleSum
  rw [zero]
  induction tree.leaves <;> simp_all

private theorem Tree.zeroWeight (tree : Tree) (price : Nat) (retained : Bool)
    (zero : tree.weight retained = 0) : eligibleSum price retained tree.leaves = 0 := by
  induction tree with
  | leaf entry =>
    simp [weight] at zero
    simp [leaves, eligibleSum, Leaf.eligible, zero]
  | branch left right leftIH rightIH =>
    simp only [weight] at zero
    simp only [leaves, eligibleSum_append, leftIH (by omega), rightIH (by omega), Nat.add_zero]

theorem Tree.eligibleAmount_eq_sum {tree : Tree} (ordered : tree.Ordered)
    (price : Nat) (retained : Bool) :
    tree.eligibleAmount price retained = eligibleSum price retained tree.leaves := by
  induction tree with
  | leaf entry =>
    cases retained <;> by_cases accepted : price ≤ entry.price <;>
      simp [eligibleAmount, eligibleSum, leaves, minPrice, maxPrice, weight, Leaf.eligible,
        Leaf.weight, accepted]
    all_goals simp_all
  | branch left right leftIH rightIH =>
    obtain ⟨hl, hr, split⟩ := ordered
    unfold eligibleAmount
    split
    · rename_i pruned
      have zero : (Tree.branch left right).weight retained = 0 := by
        simp at pruned
        exact pruned.2
      exact (zeroWeight _ _ _ zero).symm
    split
    · exact (allEligible (tree := .branch left right) ⟨hl, hr, split⟩ ‹_› retained).symm
    split
    · exact (noneEligible (tree := .branch left right) ⟨hl, hr, split⟩ ‹_› retained).symm
    change (if right.minPrice < price then right.eligibleAmount price retained
      else right.weight retained + left.eligibleAmount price retained) = _
    rw [leaves, eligibleSum_append, leftIH hl, rightIH hr]
    split
    · rename_i rejected
      rw [noneEligible hl (Nat.lt_of_le_of_lt split rejected), Nat.zero_add]
    · rename_i accepted
      rw [allEligible hr (Nat.le_of_not_gt accepted), Nat.add_comm]

def rootLeaves (root : Option Tree) : List Leaf :=
  root.elim [] Tree.leaves

def rootEligible (price : Nat) (retained : Bool) (root : Option Tree) : Nat :=
  root.elim 0 (Tree.eligibleAmount price retained)

def rootOrdered (root : Option Tree) : Prop :=
  root.elim True Tree.Ordered

theorem rootEligible_eq_sum (price : Nat) (retained : Bool)
    {root : Option Tree} (ordered : rootOrdered root) :
    rootEligible price retained root = eligibleSum price retained (rootLeaves root) := by
  cases root with
  | none => rfl
  | some tree => exact tree.eligibleAmount_eq_sum ordered price retained

theorem eligibleSum_perm {before after : List Leaf}
    (perm : before.Perm after) (price : Nat) (retained : Bool) :
    eligibleSum price retained before = eligibleSum price retained after := by
  unfold eligibleSum
  induction perm with
  | nil => rfl
  | cons _ _ ih => simp [ih]
  | swap _ _ _ => simp [Nat.add_left_comm]
  | trans _ _ left right => exact left.trans right

def combinedEligible (price : Nat) (active next : Option Tree) : Nat :=
  rootEligible price false active + rootEligible price true next

/-- The pre/post representation of a request after detach, retained-field write,
and insert. Leaf IDs, prices and full amounts of other entries are preserved.
The permutations permit changes in shape and also cover an empty root. -/
structure RequestTrees (leaf : Leaf) (r : Nat)
    (activeBefore nextBefore activeAfter nextAfter : Option Tree) : Prop where
  activeBeforeOrdered : rootOrdered activeBefore
  nextBeforeOrdered : rootOrdered nextBefore
  activeAfterOrdered : rootOrdered activeAfter
  nextAfterOrdered : rootOrdered nextAfter
  detach : (rootLeaves activeBefore).Perm (leaf :: rootLeaves activeAfter)
  insert : (rootLeaves nextAfter).Perm
    ({leaf with retainedCommitment := r} :: rootLeaves nextBefore)

/-- Both queries use the same threshold. The moved leaf retains its price, so
the change is zero when it is below the threshold. -/
theorem combinedEligible_request {leaf : Leaf} {r : Nat} {price : Nat}
    {activeBefore nextBefore activeAfter nextAfter : Option Tree}
    (trees : RequestTrees leaf r activeBefore nextBefore activeAfter nextAfter)
    (reduced : r ≤ leaf.commitment) :
    let before := combinedEligible price activeBefore nextBefore
    let after := combinedEligible price activeAfter nextAfter
    let delta := if price ≤ leaf.price then leaf.commitment - r else 0
    after + delta = before ∧ before - after = delta := by
  have detach := eligibleSum_perm trees.detach price false
  have insert := eligibleSum_perm trees.insert price true
  simp only [eligibleSum, List.map_cons, List.sum_cons] at detach insert
  simp only [combinedEligible, rootEligible_eq_sum price false trees.activeBeforeOrdered,
    rootEligible_eq_sum price true trees.nextBeforeOrdered,
    rootEligible_eq_sum price false trees.activeAfterOrdered,
    rootEligible_eq_sum price true trees.nextAfterOrdered, eligibleSum]
  by_cases eligible : price ≤ leaf.price <;>
    simp [Leaf.eligible, Leaf.weight, eligible] at detach insert ⊢ <;> omega

/-- For an eligible successful reduction, the combined amount strictly drops
by K - r, including when r = 0. An unchanged current-cohort amount can be
included as in eligibleActiveCommitment. -/
theorem eligibleActiveCommitment_request {leaf : Leaf} {r price : Nat}
    {activeBefore nextBefore activeAfter nextAfter : Option Tree}
    (trees : RequestTrees leaf r activeBefore nextBefore activeAfter nextAfter)
    (healthy : price ≤ leaf.price) (strict : r < leaf.commitment)
    (current : Option Tree) :
    let before := rootEligible price false activeBefore + rootEligible price true current +
      rootEligible price true nextBefore
    let after := rootEligible price false activeAfter + rootEligible price true current +
      rootEligible price true nextAfter
    after + (leaf.commitment - r) = before ∧
      before - after = leaf.commitment - r ∧ after < before := by
  have delta := combinedEligible_request (price := price) trees (Nat.le_of_lt strict)
  simp only [healthy, ite_true, combinedEligible] at delta
  dsimp only
  omega

/-- Compare against the existing paired retained-refresh path when its start
vertex represents the same leaf and the same two weights. The paired path's
root is independent of the two cohort roots in the eligibility query. -/
theorem combinedEligible_eq_refreshPathDelta {leaf : Leaf} {r price : Nat}
    {activeBefore nextBefore activeAfter nextAfter : Option Tree}
    (trees : RequestTrees leaf r activeBefore nextBefore activeAfter nextAfter)
    (healthy : price ≤ leaf.price) (strict : r < leaf.commitment)
    {root : Vertex}
    (path : RefreshPath ⟨leaf.id, leaf.commitment, r⟩ root) :
    combinedEligible price activeBefore nextBefore -
      combinedEligible price activeAfter nextAfter = root.oldWeight - root.newWeight := by
  have cohorts := (combinedEligible_request (price := price) trees (Nat.le_of_lt strict)).2
  rw [ite_eq_left healthy] at cohorts
  exact cohorts.trans (path.preserveDelta (Nat.le_of_lt strict)).2.symm

end Inv09
