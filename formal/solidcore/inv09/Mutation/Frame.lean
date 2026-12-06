import Completion

namespace Inv09.Mutation

private def first : Tree → Leaf
  | .leaf x => x
  | .branch l _ => first l

private def last : Tree → Leaf
  | .leaf x => x
  | .branch _ r => last r

private theorem first_mem (t : Tree) : first t ∈ t.leaves := by
  induction t with
  | leaf x => simp [first, Tree.leaves]
  | branch l r ih _ => exact List.mem_append_left _ ih

private theorem last_mem (t : Tree) : last t ∈ t.leaves := by
  induction t with
  | leaf x => simp [last, Tree.leaves]
  | branch l r _ ih => exact List.mem_append_right _ ih

private theorem first_price (t : Tree) : (first t).price = t.minPrice := by
  induction t <;> simp_all [first, Tree.minPrice]

private theorem last_price (t : Tree) : (last t).price = t.maxPrice := by
  induction t <;> simp_all [last, Tree.maxPrice]

private theorem min_le_max (t : Tree) (h : t.Ordered) : t.minPrice ≤ t.maxPrice := by
  induction t with
  | leaf x => exact Nat.le_refl _
  | branch l r il ir => exact Nat.le_trans (il h.1) (Nat.le_trans h.2.2 (ir h.2.1))

private theorem bounds (t : Tree) (h : t.Ordered) {x : Leaf} (hx : x ∈ t.leaves) :
    t.minPrice ≤ x.price ∧ x.price ≤ t.maxPrice := by
  induction t with
  | leaf a => simp_all [Tree.leaves, Tree.minPrice, Tree.maxPrice]
  | branch l r il ir =>
    obtain ⟨hl, hr, split⟩ := h
    rcases List.mem_append.mp hx with hx | hx
    · obtain ⟨lo, hi⟩ := il hl hx
      exact ⟨lo, Nat.le_trans hi (Nat.le_trans split (min_le_max r hr))⟩
    · obtain ⟨lo, hi⟩ := ir hr hx
      exact ⟨Nat.le_trans (min_le_max l hl) (Nat.le_trans split lo), hi⟩

private def priceLE (a b : Leaf) : Prop := a.price ≤ b.price

private theorem ordered_iff (t : Tree) : t.Ordered ↔ t.leaves.Pairwise priceLE := by
  induction t with
  | leaf x => simp [Tree.Ordered, Tree.leaves]
  | branch l r il ir =>
    simp only [Tree.Ordered, Tree.leaves, List.pairwise_append, ← il, ← ir]
    constructor
    · rintro ⟨hl, hr, split⟩
      exact ⟨hl, hr, fun _ ha _ hb =>
        Nat.le_trans (bounds l hl ha).2 (Nat.le_trans split (bounds r hr hb).1)⟩
    · rintro ⟨hl, hr, split⟩
      have h := split _ (last_mem l) _ (first_mem r)
      unfold priceLE at h
      rw [last_price, first_price] at h
      exact ⟨hl, hr, h⟩

/-- Bypass the selected leaf and its immediate parent, or clear a singleton root.
Ancestors give the decoded path from the cohort root to the bypass. -/
inductive Detach (index : Nat) : Leaf → Option Tree → Option Tree → Prop where
  | singleton {x} : x.id = index → Detach index x (some (.leaf x)) none
  | leftLeaf {x sibling} : x.id = index →
      Detach index x (some (.branch (.leaf x) sibling)) (some sibling)
  | rightLeaf {x sibling} : x.id = index →
      Detach index x (some (.branch sibling (.leaf x))) (some sibling)
  | left {x a b sibling} : Detach index x (some a) (some b) →
      Detach index x (some (.branch a sibling)) (some (.branch b sibling))
  | right {x a b sibling} : Detach index x (some a) (some b) →
      Detach index x (some (.branch sibling a)) (some (.branch sibling b))

theorem Detach.of_member {index : Nat} {x : Leaf} (t : Tree)
    (selected : x.id = index) (member : x ∈ t.leaves) :
    ∃ after, Detach index x (some t) after := by
  induction t with
  | leaf y =>
    have same : x = y := by simpa [Tree.leaves] using member
    subst y
    exact ⟨none, .singleton selected⟩
  | branch l r il ir =>
    rcases List.mem_append.mp member with hl | hr
    · obtain ⟨leftAfter, edit⟩ := il hl
      cases leftAfter with
      | none =>
        cases edit
        exact ⟨some r, .leftLeaf selected⟩
      | some leftAfter => exact ⟨some (.branch leftAfter r), .left edit⟩
    · obtain ⟨rightAfter, edit⟩ := ir hr
      cases rightAfter with
      | none =>
        cases edit
        exact ⟨some l, .rightLeaf selected⟩
      | some rightAfter => exact ⟨some (.branch l rightAfter), .right edit⟩

/-- A member of a represented tree has an actual leaf representation at its
mapping key in the same decoded snapshot. -/
theorem member_represents {read cursor tree} (rep : Represents read cursor tree)
    {entry : Leaf} (member : entry ∈ tree.leaves) :
    Represents read entry.id (.leaf entry) := by
  induction rep with
  | leaf nonzero index left right low high weights =>
    simp only [Tree.leaves, List.mem_singleton] at member
    subst entry
    subst_vars
    exact .leaf nonzero rfl left right low high weights
  | branch _ _ _ _ _ _ _ _ il ir =>
    rcases List.mem_append.mp member with member | member
    · exact il member
    · exact ir member

theorem Detach.perm {index x before after} (h : Detach index x before after) :
    (rootLeaves before).Perm (x :: rootLeaves after) := by
  induction h with
  | singleton _ | leftLeaf _ => exact .refl _
  | rightLeaf _ => exact List.perm_append_comm
  | left _ ih => exact ih.append_right _
  | right _ ih => exact (ih.append_left _).trans List.perm_middle

theorem Detach.selected {index x before after} (h : Detach index x before after) :
    x.id = index := by
  induction h <;> assumption

theorem Detach.member_iff {index x entry before after} (h : Detach index x before after) :
    entry ∈ rootLeaves before ↔ entry = x ∨ entry ∈ rootLeaves after :=
  h.perm.mem_iff.trans List.mem_cons

theorem Detach.sublist {index x before after} (h : Detach index x before after) :
    (rootLeaves after).Sublist (rootLeaves before) := by
  induction h with
  | singleton _ => exact List.nil_sublist _
  | leftLeaf _ => exact .cons _ (.refl _)
  | rightLeaf _ =>
    exact List.sublist_append_left _ _
  | left _ ih => exact ih.append (.refl _)
  | right _ ih => exact (List.Sublist.refl _).append ih

theorem Detach.ordered {index x before after} (h : Detach index x before after)
    (ord : rootOrdered before) : rootOrdered after := by
  cases after with
  | none => trivial
  | some a =>
    apply (ordered_iff a).mpr
    apply List.Pairwise.sublist h.sublist
    cases before with
    | none => exact .nil
    | some b => exact (ordered_iff b).mp ord

/-- Position IDs break price ties. They are separate from the mapping keys. -/
private def beforeKey (positionId : Nat → Nat) (a b : Leaf) : Prop :=
  a.price < b.price ∨ (a.price = b.price ∧ positionId a.id < positionId b.id)

private instance (positionId : Nat → Nat) (a b : Leaf) : Decidable (beforeKey positionId a b) :=
  inferInstanceAs (Decidable (_ ∨ (_ ∧ _)))

def insert (positionId : Nat → Nat) (x : Leaf) : Tree → Tree
  | .leaf y =>
    if beforeKey positionId x y then .branch (.leaf x) (.leaf y)
    else .branch (.leaf y) (.leaf x)
  | .branch l r =>
    if beforeKey positionId x (first r) then .branch (insert positionId x l) r
    else .branch l (insert positionId x r)

def insertRoot (positionId : Nat → Nat) (x : Leaf) : Option Tree → Tree
  | none => .leaf x
  | some t => insert positionId x t

theorem insert_perm (positionId : Nat → Nat) (x : Leaf) (t : Tree) :
    (insert positionId x t).leaves.Perm (x :: t.leaves) := by
  induction t with
  | leaf y =>
    unfold insert
    split
    · exact .refl _
    · exact .swap _ _ _
  | branch l r il ir =>
    unfold insert
    split
    · exact il.append_right _
    · exact (ir.append_left _).trans List.perm_middle

theorem insert_ordered (positionId : Nat → Nat) (x : Leaf) (t : Tree)
    (ord : t.Ordered) : (insert positionId x t).Ordered := by
  induction t with
  | leaf y =>
    unfold insert
    by_cases h : beforeKey positionId x y
    · rw [ite_eq_left h]
      unfold beforeKey at h
      exact ⟨trivial, trivial, by change x.price ≤ y.price; omega⟩
    · rw [ite_eq_right h]
      unfold beforeKey at h
      exact ⟨trivial, trivial, by change y.price ≤ x.price; omega⟩
  | branch l r il ir =>
    obtain ⟨hl, hr, split⟩ := ord
    have old : ∀ a ∈ l.leaves, ∀ b ∈ r.leaves, priceLE a b :=
      fun _ ha _ hb => Nat.le_trans (bounds l hl ha).2
        (Nat.le_trans split (bounds r hr hb).1)
    rw [ordered_iff]
    unfold insert
    by_cases h : beforeKey positionId x (first r)
    · rw [ite_eq_left h]
      simp only [Tree.leaves, List.pairwise_append]
      refine ⟨(ordered_iff _).mp (il hl), (ordered_iff _).mp hr, ?_⟩
      intro a ha b hb
      rcases List.mem_cons.mp ((insert_perm positionId x l).mem_iff.mp ha) with rfl | ha
      · have lb := (bounds r hr hb).1
        rw [← first_price] at lb
        unfold beforeKey at h
        unfold priceLE
        omega
      · exact old a ha b hb
    · rw [ite_eq_right h]
      simp only [Tree.leaves, List.pairwise_append]
      refine ⟨(ordered_iff _).mp hl, (ordered_iff _).mp (ir hr), ?_⟩
      intro a ha b hb
      rcases List.mem_cons.mp ((insert_perm positionId x r).mem_iff.mp hb) with rfl | hb
      · have ub := (bounds l hl ha).2
        rw [← first_price] at split
        unfold beforeKey at h
        unfold priceLE
        omega
      · exact old a ha b hb

/-- Either reassociation is allowed at any subtree. Two steps cover a double rotation.
The refresh-only arm leaves the abstract tree unchanged. -/
inductive Repair : Tree → Tree → Prop where
  | refl (t) : Repair t t
  | rotateLeft (a b c) : Repair (.branch a (.branch b c)) (.branch (.branch a b) c)
  | rotateRight (a b c) : Repair (.branch (.branch a b) c) (.branch a (.branch b c))
  | left {a b} (r) : Repair a b → Repair (.branch a r) (.branch b r)
  | right {a b} (l) : Repair a b → Repair (.branch l a) (.branch l b)
  | trans {a b c} : Repair a b → Repair b c → Repair a c

theorem Repair.leaves {before after} (h : Repair before after) : before.leaves = after.leaves := by
  induction h <;> simp_all [Tree.leaves, List.append_assoc]

theorem Repair.ordered {before after} (h : Repair before after) (ord : before.Ordered) :
    after.Ordered := by
  rw [ordered_iff, ← h.leaves, ← ordered_iff]
  exact ord

inductive RepairRoot : Option Tree → Option Tree → Prop where
  | empty : RepairRoot none none
  | nonempty {a b} : Repair a b → RepairRoot (some a) (some b)

theorem RepairRoot.leaves {a b} (h : RepairRoot a b) : rootLeaves a = rootLeaves b := by
  cases h with
  | empty => rfl
  | nonempty h => exact h.leaves

theorem RepairRoot.ordered {a b} (h : RepairRoot a b) (ord : rootOrdered a) :
    rootOrdered b := by
  cases h with
  | empty => trivial
  | nonempty h => exact h.ordered ord

theorem insertRoot_perm (positionId : Nat → Nat) (x : Leaf) (root : Option Tree) :
    (insertRoot positionId x root).leaves.Perm (x :: rootLeaves root) := by
  cases root with
  | none => exact .refl _
  | some t => exact insert_perm positionId x t

theorem insertRoot_ordered (positionId : Nat → Nat) (x : Leaf) (root : Option Tree)
    (ord : rootOrdered root) : (insertRoot positionId x root).Ordered := by
  cases root with
  | none => trivial
  | some t => exact insert_ordered positionId x t ord

/-- The selected leaf and every untouched leaf are accounted for with multiplicity.
The moved leaf's only projected field change is the retained target write. -/
theorem requestTrees_of_edits {index x remaining active next bypass active' next'}
    (positionId : Nat → Nat)
    (detach : Detach index x active bypass)
    (repairActive : RepairRoot bypass active')
    (repairNext : RepairRoot
      (some (insertRoot positionId {x with retainedCommitment := remaining} next)) next')
    (activeOrdered : rootOrdered active) (nextOrdered : rootOrdered next) :
    RequestTrees x remaining active next active' next' := by
  refine ⟨activeOrdered, nextOrdered, repairActive.ordered (detach.ordered activeOrdered),
    repairNext.ordered (insertRoot_ordered _ _ _ nextOrdered), ?_, ?_⟩
  · rw [← repairActive.leaves]
    exact detach.perm
  · rw [← repairNext.leaves]
    exact insertRoot_perm _ _ _

theorem RequestTrees.membership {x remaining active next active' next'}
    (trees : RequestTrees x remaining active next active' next') (entry : Leaf) :
    (entry ∈ rootLeaves active ↔ entry = x ∨ entry ∈ rootLeaves active') ∧
    (entry ∈ rootLeaves next' ↔ entry = {x with retainedCommitment := remaining} ∨
      entry ∈ rootLeaves next) :=
  ⟨trees.detach.mem_iff.trans List.mem_cons, trees.insert.mem_iff.trans List.mem_cons⟩

theorem request_transition_of_edits
    {index x remaining price active next bypass active' next'}
    (positionId : Nat → Nat)
    (detach : Detach index x active bypass)
    (repairActive : RepairRoot bypass active')
    (repairNext : RepairRoot
      (some (insertRoot positionId {x with retainedCommitment := remaining} next)) next')
    (activeOrdered : rootOrdered active) (nextOrdered : rootOrdered next)
    (reduction : Source.requestReduces x.commitment remaining)
    (current : Option Tree) :
    let query := Source.eligibleActiveCommitment (rootEligible price)
    query active' current next' +
      (if price ≤ x.price then x.commitment - remaining else 0) = query active current next := by
  have reserved : Source.requestReduction x.commitment remaining =
      some (x.commitment - remaining) := by
    exact ite_eq_left (Nat.le_of_lt reduction)
  exact request_transition (requestTrees_of_edits positionId detach repairActive repairNext
    activeOrdered nextOrdered) reduction reserved current

def rootWeight (mode : Bool) (root : Option Tree) : Nat :=
  root.elim 0 (Tree.weight mode)

private theorem weight_sum (mode : Bool) (tree : Tree) :
    tree.weight mode = (tree.leaves.map (Leaf.weight mode)).sum := by
  induction tree <;> simp_all [Tree.weight, Tree.leaves]

private theorem rootWeight_sum (mode : Bool) (root : Option Tree) :
    rootWeight mode root = ((rootLeaves root).map (Leaf.weight mode)).sum := by
  cases root with
  | none => rfl
  | some t => exact weight_sum mode t

theorem Repair.weight {a b} (h : Repair a b) (mode : Bool) :
    a.weight mode = b.weight mode := by
  rw [weight_sum, weight_sum, h.leaves]

/-- At every threshold and in either query mode, detach removes exactly the
old leaf contribution and insertion adds exactly the updated contribution. -/
theorem RequestTrees.eligible_frame {x remaining active next active' next'}
    (trees : RequestTrees x remaining active next active' next')
    (price : Nat) (mode : Bool) :
    rootEligible price mode active = x.eligible price mode + rootEligible price mode active' ∧
    rootEligible price mode next' =
      ({x with retainedCommitment := remaining} : Leaf).eligible price mode +
        rootEligible price mode next := by
  rw [rootEligible_eq_sum _ _ trees.activeBeforeOrdered,
    rootEligible_eq_sum _ _ trees.activeAfterOrdered, rootEligible_eq_sum _ _ trees.nextAfterOrdered,
    rootEligible_eq_sum _ _ trees.nextBeforeOrdered]
  exact ⟨eligibleSum_perm trees.detach _ _, eligibleSum_perm trees.insert _ _⟩

theorem RequestTrees.weight_frame {x remaining active next active' next'}
    (trees : RequestTrees x remaining active next active' next') (mode : Bool) :
    rootWeight mode active = x.weight mode + rootWeight mode active' ∧
    rootWeight mode next' = ({x with retainedCommitment := remaining} : Leaf).weight mode +
      rootWeight mode next := by
  simp only [rootWeight_sum]
  have detach := eligibleSum_perm trees.detach 0 mode
  have insert := eligibleSum_perm trees.insert 0 mode
  simpa [eligibleSum, Leaf.eligible] using! And.intro detach insert

/-- Empty roots have no cached contribution, regardless of the words at key zero. -/
def storedRootWeight (read : NodeWords) (mode : Bool) (cursor : Nat) : Nat :=
  if cursor = 0 then 0 else storedWeight read mode cursor

def RepresentsRoot (read : NodeWords) (cursor : Nat) : Option Tree → Prop
  | none => cursor = 0
  | some tree => Represents read cursor tree

theorem RepresentsRoot.weight_read {read cursor root} (rep : RepresentsRoot read cursor root)
    (mode : Bool) : storedRootWeight read mode cursor = rootWeight mode root := by
  cases root with
  | none =>
    change cursor = 0 at rep
    simp [rep, storedRootWeight, rootWeight]
  | some tree =>
    change Represents read cursor tree at rep
    have nonzero : cursor ≠ 0 := by cases rep <;> assumption
    simpa [storedRootWeight, nonzero, rootWeight] using rep.weight_read mode

theorem RequestTrees.stored_weight_frame {x remaining active next active' next'}
    {before after : NodeWords} {a n a' n' : Nat}
    (trees : RequestTrees x remaining active next active' next')
    (activeBefore : RepresentsRoot before a active) (nextBefore : RepresentsRoot before n next)
    (activeAfter : RepresentsRoot after a' active') (nextAfter : RepresentsRoot after n' next')
    (mode : Bool) :
    storedRootWeight before mode a = x.weight mode + storedRootWeight after mode a' ∧
    storedRootWeight after mode n' = ({x with retainedCommitment := remaining} : Leaf).weight mode +
      storedRootWeight before mode n := by
  rw [activeBefore.weight_read, nextBefore.weight_read, activeAfter.weight_read, nextAfter.weight_read]
  exact RequestTrees.weight_frame trees mode

/-- Rebuild the existing branch representation from checked refresh results,
given child representations at the write boundary and the link/endpoint readbacks. -/
theorem represents_branch_of_refresh {read : NodeWords} {cursor leftId rightId : Nat}
    {left right : Tree}
    (nonzero : cursor ≠ 0)
    (leftLink : read cursor Source.leftOffset = leftId)
    (rightLink : read cursor Source.rightOffset = rightId)
    (low : read cursor Source.priceOffset = left.minPrice)
    (high : read cursor Source.maximumPriceOffset = right.maxPrice)
    (leftRep : Represents read leftId left) (rightRep : Represents read rightId right)
    (full : Word.add (storedWeight read false leftId) (storedWeight read false rightId) =
      some (storedWeight read false cursor))
    (retained : refreshAt read cursor = some (storedWeight read true cursor)) :
    Represents read cursor (.branch left right) := by
  refine .branch nonzero leftLink rightLink low high ?_ leftRep rightRep
  intro mode
  cases mode with
  | false =>
    rw [Tree.weight, ← leftRep.weight_read, ← rightRep.weight_read]
    exact Word.add_value full
  | true =>
    unfold refreshAt at retained
    rw [leftLink, rightLink] at retained
    rw [Tree.weight, ← leftRep.weight_read, ← rightRep.weight_read]
    exact Word.add_value retained

end Inv09.Mutation
