import Eligibility

namespace Inv09

/-- Node words indexed by mapping key and the solc-reported struct word offset. -/
abbrev NodeWords := Nat → Nat → Nat

def storedWeight (read : NodeWords) (retained : Bool) (id : Nat) : Nat :=
  read id (if retained then Source.retainedCommitmentOffset else Source.commitmentOffset)

/-- The selected assignment reads the children through the current parent links. -/
def refreshAt (read : NodeWords) (parent : Nat) : Option Nat :=
  Source.refreshRetained
    (storedWeight read true (read parent Source.leftOffset))
    (storedWeight read true (read parent Source.rightOffset))

def RefreshEdge.ofReadback {child parent : Vertex} (before after : NodeWords)
    (left right sibling : Nat) (changeLeft : Bool)
    (oldLeft : before parent.id Source.leftOffset = left)
    (oldRight : before parent.id Source.rightOffset = right)
    (newLeft : after parent.id Source.leftOffset = left)
    (newRight : after parent.id Source.rightOffset = right)
    (changed : (if changeLeft then left else right) = child.id)
    (oldChild : storedWeight before true child.id = child.oldWeight)
    (newChild : storedWeight after true child.id = child.newWeight)
    (oldSibling : storedWeight before true (if changeLeft then right else left) = sibling)
    (newSibling : storedWeight after true (if changeLeft then right else left) = sibling)
    (oldWrite : refreshAt before parent.id = some parent.oldWeight)
    (newWrite : refreshAt after parent.id = some parent.newWeight) :
    RefreshEdge child parent := by
  unfold refreshAt at oldWrite newWrite
  rw [oldLeft, oldRight] at oldWrite
  rw [newLeft, newRight] at newWrite
  refine ⟨changeLeft, sibling, ?_, ?_⟩ <;> cases changeLeft <;> simp_all

/-- The selected Solidity loop, with explicit fuel and uint256 accumulator checks. -/
def cursorQuery (read : NodeWords) (price : Nat) (retained : Bool) :
    Nat → Nat → Nat → Option Nat
  | 0, _, _ => none
  | fuel + 1, cursor, amount =>
    if cursor = 0 then some amount
    else if retained && storedWeight read true cursor == 0 then some amount
    else if price ≤ read cursor Source.priceOffset then
      Word.add amount (storedWeight read retained cursor)
    else if read cursor Source.maximumPriceOffset < price then some amount
    else
      let right := read cursor Source.rightOffset
      if read right Source.priceOffset < price then cursorQuery read price retained fuel right amount
      else do
        let amount ← Word.add amount (storedWeight read retained right)
        cursorQuery read price retained fuel (read cursor Source.leftOffset) amount

/-- The selected tree words at a nonzero cursor represent the logical subtree.
The leaf ID is the mapping key. Topology and consistent caches are premises. -/
inductive Represents (read : NodeWords) : Nat → Tree → Prop
  | leaf {id entry} :
      id ≠ 0 → entry.id = id →
      read id Source.leftOffset = 0 → read id Source.rightOffset = 0 →
      read id Source.priceOffset = entry.price → read id Source.maximumPriceOffset = entry.price →
      (∀ mode, storedWeight read mode id = entry.weight mode) →
      Represents read id (.leaf entry)
  | branch {id leftId rightId left right} :
      id ≠ 0 → read id Source.leftOffset = leftId → read id Source.rightOffset = rightId →
      read id Source.priceOffset = left.minPrice → read id Source.maximumPriceOffset = right.maxPrice →
      (∀ mode, storedWeight read mode id = (Tree.branch left right).weight mode) →
      Represents read leftId left → Represents read rightId right →
      Represents read id (.branch left right)

theorem Represents.min_read {read cursor tree} (rep : Represents read cursor tree) :
    read cursor Source.priceOffset = tree.minPrice := by
  cases rep <;> assumption

theorem Represents.weight_read {read cursor tree} (rep : Represents read cursor tree)
    (mode : Bool) : storedWeight read mode cursor = tree.weight mode := by
  cases rep with
  | leaf _ _ _ _ _ _ weights => exact weights mode
  | branch _ _ _ _ _ weights _ _ => exact weights mode

theorem Represents.query_value {read cursor tree}
    (rep : Represents read cursor tree) (price : Nat) (retained : Bool)
    {fuel amount value : Nat}
    (ok : cursorQuery read price retained fuel cursor amount = some value) :
    value = amount + tree.eligibleAmount price retained := by
  induction rep generalizing fuel amount value with
  | @leaf id entry nonzero _ _ _ low high weights =>
    cases fuel with
    | zero => simp [cursorQuery] at ok
    | succ fuel =>
      have pruneEq : (retained && entry.weight true == 0) =
          (retained && entry.weight retained == 0) := by cases retained <;> rfl
      simp only [cursorQuery, nonzero, ite_false, weights, pruneEq, low, high] at ok
      by_cases zero : (retained && entry.weight retained == 0) = true
      · simp only [zero, ite_true, Option.some.injEq] at ok
        simpa [Tree.eligibleAmount, Tree.weight, zero] using ok.symm
      · by_cases accepts : price ≤ entry.price
        · simp only [zero, accepts, ite_true] at ok
          simpa [Tree.eligibleAmount, Tree.weight, Tree.minPrice, zero, accepts] using Word.add_value ok
        · have rejected := Nat.lt_of_not_ge accepts
          simp only [zero, Bool.false_eq_true, ite_false, accepts, rejected, ite_true, Option.some.injEq] at ok
          simpa [Tree.eligibleAmount, Tree.weight, Tree.minPrice, Tree.maxPrice, zero, accepts,
            rejected] using ok.symm
  | @branch id leftId rightId left right nonzero leftKey rightKey low high weights leftRep rightRep leftIH rightIH =>
    cases fuel with
    | zero => simp [cursorQuery] at ok
    | succ fuel =>
      have pruneEq : (retained && (Tree.branch left right).weight true == 0) =
          (retained && (Tree.branch left right).weight retained == 0) := by cases retained <;> rfl
      simp only [cursorQuery, nonzero, ite_false, weights, pruneEq, low, high] at ok
      rw [Tree.eligibleAmount]
      change _ = _ + (if retained && (Tree.branch left right).weight retained == 0 then 0
        else if price ≤ left.minPrice then (Tree.branch left right).weight retained
        else if right.maxPrice < price then 0
        else if right.minPrice < price then right.eligibleAmount price retained
        else right.weight retained + left.eligibleAmount price retained)
      by_cases zero : (retained && (Tree.branch left right).weight retained == 0) = true
      · simp [zero] at ok ⊢
        exact ok.symm
      simp only [zero, Bool.false_eq_true, ite_false] at ok ⊢
      by_cases accepts : price ≤ left.minPrice
      · simp only [accepts, ite_true] at ok ⊢
        exact Word.add_value ok
      simp only [accepts, ite_false] at ok ⊢
      by_cases rejects : right.maxPrice < price
      · simp [rejects] at ok ⊢
        exact ok.symm
      simp only [rejects, ite_false] at ok ⊢
      rw [rightKey, rightRep.min_read] at ok
      by_cases goRight : right.minPrice < price
      · simp only [goRight, ite_true] at ok ⊢
        exact rightIH ok
      · simp only [goRight, ite_false] at ok ⊢
        rw [leftKey, rightRep.weight_read] at ok
        cases added : Word.add amount (right.weight retained) with
        | none => simp [added] at ok
        | some sum =>
          simp [added] at ok
          rw [leftIH ok, Word.add_value added, Nat.add_assoc]

/-- Every normally returned cursor-loop value is the exact sum of eligible
leaves in the represented ordered subtree. -/
theorem stored_query_eq_sum {read cursor tree}
    (rep : Represents read cursor tree) (ordered : tree.Ordered) {price fuel value : Nat} {retained : Bool}
    (ok : cursorQuery read price retained fuel cursor 0 = some value) :
    value = eligibleSum price retained tree.leaves := by
  rw [rep.query_value price retained ok, Nat.zero_add, tree.eligibleAmount_eq_sum ordered]

theorem empty_query {read price retained fuel value}
    (ok : cursorQuery read price retained fuel 0 0 = some value) : value = 0 := by
  cases fuel <;> simp [cursorQuery] at ok
  exact ok.symm

/-- Observation of one root read by either of the index's public cohort queries. -/
theorem root_query_value {read cursor root price fuel value retained}
    (rep : match root with
      | none => cursor = 0
      | some tree => Represents read cursor tree)
    (ok : cursorQuery read price retained fuel cursor 0 = some value) :
    value = rootEligible price retained root := by
  cases root with
  | none =>
    change cursor = 0 at rep
    subst cursor
    exact empty_query ok
  | some tree =>
    simpa [rootEligible] using (Represents.query_value rep price retained ok)

theorem checked_cohort_total {active current next first total : Nat}
    (firstTwo : Word.add active current = some first)
    (all : Word.add first next = some total) :
    total = active + current + next := by
  rw [Word.add_value all, Word.add_value firstTwo]

end Inv09
