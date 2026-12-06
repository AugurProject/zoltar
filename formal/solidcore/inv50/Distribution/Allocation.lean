import IndexFees

namespace Inv50.Distribution
open Inv22.IndexFees

def part (cash weight total : Nat) := cash * weight / total

theorem part_growth (x y k total : Nat) (order : x ≤ y) (weight : k ≤ total) :
    part x k total ≤ part y k total ∧ part y k total ≤ part x k total + (y - x) := by
  constructor
  · exact Nat.div_le_div_right (Nat.mul_le_mul_right k order)
  · by_cases zero : total = 0
    · simp [part, zero]
    have positive : 0 < total := Nat.pos_of_ne_zero zero
    have mul := Nat.mul_le_mul_left (y - x) weight
    have eq : y * k = x * k + (y - x) * k := by
      rw [← Nat.add_mul, Nat.add_sub_of_le order]
    unfold part
    rw [eq]
    calc
      (x * k + (y - x) * k) / total ≤ (x * k + (y - x) * total) / total :=
        Nat.div_le_div_right (Nat.add_le_add_left mul _)
      _ = x * k / total + (y - x) := by rw [Nat.mul_comm (y - x), Nat.add_mul_div_left _ _ positive]

theorem part_le (x k total : Nat) (weight : k ≤ total) : part x k total ≤ x := by
  simpa [part] using (part_growth 0 x k total (Nat.zero_le _) weight).2

theorem split_growth (x y k total : Nat) (order : x ≤ y) (weight : k ≤ total) :
    part x k total ≤ part y k total ∧
    x - part x k total ≤ y - part y k total := by
  have ⟨floorOrder, floorBound⟩ := part_growth x y k total order weight
  have xBound := part_le x k total weight
  have yBound := part_le y k total weight
  exact ⟨floorOrder, by omega⟩

/-- Same topology, IDs and commitments, with only fees increasing. -/
inductive Growth : Tree → Tree → Prop where
  | leaf (h : x ≤ y) : Growth (.leaf key k x) (.leaf key k y)
  | branch (l : Growth l₁ l₂) (r : Growth r₁ r₂) (h : x ≤ y) :
      Growth (.branch l₁ r₁ x) (.branch l₂ r₂ y)

theorem Growth.refl (t : Tree) : Growth t t := by
  induction t with
  | leaf => exact .leaf (Nat.le_refl _)
  | branch _ _ _ l r => exact .branch l r (Nat.le_refl _)

theorem Growth.weight_eq (h : Growth a b) : weight a = weight b := by
  induction h <;> simp_all [weight]

/-- Root-first evaluation from the existing index fee projection. -/
def owned (t : Tree) (carry id : Nat) :=
  ((book t carry).map fun (key, fee) => if key = id then fee else 0).sum

@[simp] theorem owned_leaf (key k fee carry id : Nat) :
    owned (.leaf key k fee) carry id = (if key = id then fee + carry else 0) := by
  simp [owned, book]

theorem owned_branch (l r : Tree) (fees carry id : Nat) :
    owned (.branch l r fees) carry id =
      owned l (leftPart l r (fees + carry)) id +
      owned r (fees + carry - leftPart l r (fees + carry)) id := by
  simp [owned, book]

/-- The selected position's increase is bounded by the increase in subtree funds. -/
theorem Growth.owned_bounds (h : Growth a b) (carryOrder : x ≤ y) (id : Nat) :
    owned a x id ≤ owned b y id ∧
    owned b y id + (storedFees a + x) ≤ owned a x id + (storedFees b + y) := by
  induction h generalizing x y with
  | leaf h =>
    simp only [owned_leaf, storedFees]
    split <;> omega
  | @branch l₁ l₂ r₁ r₂ p q l r tags left right =>
    have order : p + x ≤ q + y := Nat.add_le_add tags carryOrder
    have weights : leftPart l₂ r₂ (q + y) =
        part (q + y) (weight l₁) (weight l₁ + weight r₁) := by
      simp [leftPart, part, l.weight_eq, r.weight_eq]
    have ⟨floorOrder, restOrder⟩ :=
      split_growth (p + x) (q + y) (weight l₁) (weight l₁ + weight r₁) order (by omega)
    rw [← weights] at floorOrder restOrder
    change leftPart l₁ r₁ (p + x) ≤ _ at floorOrder
    change p + x - leftPart l₁ r₁ (p + x) ≤ _ at restOrder
    have hl := left floorOrder
    have hr := right restOrder
    have bl := leftPart_le l₁ r₁ (p + x)
    have br := leftPart_le l₂ r₂ (q + y)
    rw [owned_branch, owned_branch]
    simp only [storedFees]
    omega

def eligible (healthy : Nat → Bool) : Tree → Nat
  | .leaf id k _ => if healthy id then k else 0
  | .branch l r _ => eligible healthy l + eligible healthy r

def whole (healthy : Nat → Bool) : Tree → Bool
  | .leaf id _ _ => healthy id
  | .branch l r _ => whole healthy l && whole healthy r

theorem eligible_le (healthy : Nat → Bool) (t : Tree) : eligible healthy t ≤ weight t := by
  induction t with
  | leaf => simp [eligible, weight]; split <;> omega
  | branch _ _ _ l r => exact Nat.add_le_add l r

theorem Growth.eligible_eq (h : Growth a b) (healthy : Nat → Bool) :
    eligible healthy a = eligible healthy b := by
  induction h <;> simp_all [eligible]

theorem Growth.whole_eq (h : Growth a b) (healthy : Nat → Bool) :
    whole healthy a = whole healthy b := by
  induction h <;> simp_all [whole]

/-- On the ordered health boundary the index tags the whole right subtree
    first, then recurses left with the residual. With zero right eligibility
    it passes the full amount to the applicable child. -/
def creditTree (healthy : Nat → Bool) : Tree → Nat → Tree
  | .leaf id k fees, cash =>
    .leaf id k (fees + if healthy id then cash else 0)
  | .branch l r fees, cash =>
    if whole healthy (.branch l r fees) then .branch l r (fees + cash)
    else
      let right := part cash (eligible healthy r) (eligible healthy l + eligible healthy r)
      .branch (creditTree healthy l (cash - right)) (creditTree healthy r right) fees

theorem Growth.creditTree (h : Growth a b) (healthy : Nat → Bool) (order : x ≤ y) :
    Growth (creditTree healthy a x) (creditTree healthy b y) := by
  induction h generalizing x y with
  | @leaf p q id k fees =>
    simp only [Inv50.Distribution.creditTree]
    by_cases health : healthy id
    · simp [health]; exact .leaf (Nat.add_le_add fees order)
    · simp [health]; exact .leaf fees
  | @branch l₁ l₂ r₁ r₂ p q l r tags left right =>
    have full := (Growth.branch l r tags).whole_eq healthy
    simp only [whole] at full
    simp only [Inv50.Distribution.creditTree, whole, ← full, ← l.eligible_eq healthy, ← r.eligible_eq healthy]
    by_cases hw : (whole healthy l₁ && whole healthy r₁) = true
    · simp only [hw, ↓reduceIte]
      exact .branch l r (Nat.add_le_add tags order)
    · simp only [Bool.not_eq_true] at hw
      simp only [hw, Bool.false_eq_true, ↓reduceIte]
      have ⟨floorOrder, restOrder⟩ := split_growth x y (eligible healthy r₁)
        (eligible healthy l₁ + eligible healthy r₁) order (by omega)
      exact .branch (left restOrder) (right floorOrder) tags

@[simp] theorem creditTree_zero (healthy : Nat → Bool) (t : Tree) :
    creditTree healthy t 0 = t := by
  induction t <;> simp_all [creditTree, part]

theorem creditTree_budget (healthy : Nat → Bool) (t : Tree) (cash : Nat)
    (funded : eligible healthy t = 0 → cash = 0) :
    storedFees (creditTree healthy t cash) = storedFees t + cash := by
  induction t generalizing cash with
  | leaf id k fee =>
    cases h : healthy id
    · have zero := funded (by simp [eligible, h])
      simp [zero]
    · simp [creditTree, storedFees, h]
  | branch l r fees left right =>
    simp only [creditTree]
    split
    · simp [storedFees]; omega
    · simp only [storedFees]
      have h := part_le cash (eligible healthy r) (eligible healthy l + eligible healthy r) (by omega)
      rw [left, right]
      · omega
      · intro zero
        simp [part, zero]
      · intro zero
        by_cases noRight : eligible healthy r = 0
        · have := funded (by simp [eligible, zero, noRight])
          simp [this, part]
        · simp [part, zero, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero noRight)]

/-- Nonempty roots in active, current, next order. Omitted empty roots have
    zero weight and are skipped by the Solidity loop. -/
abbrev Roots := List Tree

def totalWeight (roots : Roots) := (roots.map weight).sum
def totalEligible (healthy : Nat → Bool) (roots : Roots) := (roots.map (eligible healthy)).sum
def stored (roots : Roots) := (roots.map storedFees).sum
def preview (roots : Roots) (key : Nat) := (roots.map fun t => owned t 0 key).sum

def assignBatches (healthy : Nat → Bool) : Roots → Nat → Roots
  | [], _ => []
  | t :: ts, cash =>
    let slice := part cash (eligible healthy t) (totalEligible healthy (t :: ts))
    creditTree healthy t slice :: assignBatches healthy ts (cash - slice)

def assigned (healthy : Nat → Bool) (roots : Roots) (cash : Nat) :=
  part cash (totalEligible healthy roots) (totalWeight roots)

def allocate (healthy : Nat → Bool) (roots : Roots) (cash : Nat) :=
  assignBatches healthy roots (assigned healthy roots cash)

def unassigned (healthy : Nat → Bool) (roots : Roots) (cash : Nat) :=
  cash - assigned healthy roots cash

inductive RootGrowth : Roots → Roots → Prop where
  | nil : RootGrowth [] []
  | cons (head : Growth a b) (tail : RootGrowth as bs) : RootGrowth (a :: as) (b :: bs)

theorem roots_refl (roots : Roots) : RootGrowth roots roots := by
  induction roots with
  | nil => exact .nil
  | cons t _ ih => exact .cons (Growth.refl t) ih

theorem totalEligible_le (healthy : Nat → Bool) (roots : Roots) :
    totalEligible healthy roots ≤ totalWeight roots := by
  induction roots with
  | nil => simp [totalEligible, totalWeight]
  | cons t _ ih => exact Nat.add_le_add (eligible_le healthy t) ih

theorem root_weights (h : RootGrowth a b) (healthy : Nat → Bool) :
    totalWeight a = totalWeight b ∧ totalEligible healthy a = totalEligible healthy b := by
  induction h with
  | nil => simp
  | cons head _ tail =>
    simp [totalWeight, totalEligible] at tail ⊢
    rw [head.weight_eq, head.eligible_eq healthy, tail.1, tail.2]
    exact ⟨rfl, rfl⟩

theorem assignBatches_growth (h : RootGrowth a b) (healthy : Nat → Bool) (order : x ≤ y) :
    RootGrowth (assignBatches healthy a x) (assignBatches healthy b y) := by
  induction h generalizing x y with
  | nil => exact .nil
  | @cons a b as bs head tail ih =>
    have wt := (root_weights (.cons head tail) healthy).2
    have le : eligible healthy a ≤ totalEligible healthy (a :: as) := by
      simp [totalEligible]
    have ⟨first, rest⟩ := split_growth x y (eligible healthy a)
      (totalEligible healthy (a :: as)) order le
    unfold assignBatches
    rw [← head.eligible_eq healthy, ← wt]
    exact .cons (head.creditTree healthy first) (ih rest)

theorem allocate_growth (h : RootGrowth a b) (healthy : Nat → Bool) (order : x ≤ y) :
    RootGrowth (allocate healthy a x) (allocate healthy b y) := by
  have ⟨total, eligible⟩ := root_weights h healthy
  apply assignBatches_growth h
  unfold assigned
  rw [← total, ← eligible]
  exact (part_growth _ _ _ _ order (totalEligible_le healthy a)).1

theorem assignBatches_budget (healthy : Nat → Bool) (roots : Roots) (cash : Nat)
    (funded : totalEligible healthy roots = 0 → cash = 0) :
    stored (assignBatches healthy roots cash) = stored roots + cash := by
  induction roots generalizing cash with
  | nil => simp [assignBatches, stored, funded rfl]
  | cons t ts ih =>
    let k := eligible healthy t
    let rest := totalEligible healthy ts
    let slice := part cash k (k + rest)
    have bound : slice ≤ cash := part_le _ _ _ (by omega)
    have head := creditTree_budget healthy t slice (by
      intro zero
      simp [slice, k, part, zero])
    have tail := ih (cash - slice) (by
      intro zero
      by_cases empty : k = 0
      · have : cash = 0 := funded (by change k + rest = 0; omega)
        omega
      · simp [slice, show rest = 0 from zero, part, Nat.mul_div_cancel _ (Nat.pos_of_ne_zero empty)])
    change storedFees (creditTree healthy t slice) + stored (assignBatches healthy ts (cash - slice)) =
      storedFees t + stored ts + cash
    rw [head, tail]
    omega

@[simp] theorem assignBatches_zero (healthy : Nat → Bool) (roots : Roots) :
    assignBatches healthy roots 0 = roots := by
  induction roots <;> simp_all [assignBatches, part]

@[simp] theorem allocate_zero (healthy : Nat → Bool) (roots : Roots) :
    allocate healthy roots 0 = roots := by
  simp [allocate, assigned, part]

theorem allocate_budget (healthy : Nat → Bool) (roots : Roots) (cash : Nat) :
    stored (allocate healthy roots cash) = stored roots + assigned healthy roots cash ∧
    assigned healthy roots cash + unassigned healthy roots cash = cash := by
  have bound := part_le cash _ _ (totalEligible_le healthy roots)
  exact ⟨assignBatches_budget healthy roots _ (by intro zero; simp [assigned, part, zero]),
    Nat.add_sub_of_le bound⟩

theorem preview_bounds (h : RootGrowth a b) (key : Nat) :
    preview a key ≤ preview b key ∧
    preview b key + stored a ≤ preview a key + stored b := by
  induction h with
  | nil => simp [preview, stored]
  | cons head _ ih =>
    have limits := head.owned_bounds (Nat.le_refl 0) key
    simp only [preview, stored, List.map_cons, List.sum_cons] at ih ⊢
    omega

/-- Cumulative leaf entitlements include the effects of pending internal
    tags exactly once. The result uses the current index budget lemma. -/
theorem previewed_budget (roots : Roots) :
    (roots.map fun t => ((book t 0).map Prod.snd).sum).sum = stored roots := by
  induction roots with
  | nil => rfl
  | cons t ts ih =>
    simp only [stored, List.map_cons, List.sum_cons] at ih ⊢
    rw [book_conserves t 0, Nat.add_zero, ih]

theorem allocate_preview_assigned (healthy : Nat → Bool) (roots : Roots) (x y key : Nat)
    (order : assigned healthy roots x ≤ assigned healthy roots y) :
    preview (allocate healthy roots x) key ≤ preview (allocate healthy roots y) key ∧
    preview (allocate healthy roots y) key + assigned healthy roots x ≤
      preview (allocate healthy roots x) key + assigned healthy roots y := by
  have growth : RootGrowth (allocate healthy roots x) (allocate healthy roots y) :=
    assignBatches_growth (roots_refl roots) healthy order
  have bounds := preview_bounds growth key
  rw [(allocate_budget healthy roots x).1, (allocate_budget healthy roots y).1] at bounds
  omega

/-- At fixed state, each raw deposit can increase a position's claimable
    balance by at most the increase in the assigned part of that deposit. -/
theorem allocate_preview (healthy : Nat → Bool) (roots : Roots) (x y key : Nat)
    (order : x ≤ y) :
    preview (allocate healthy roots x) key ≤ preview (allocate healthy roots y) key ∧
    preview (allocate healthy roots y) key + assigned healthy roots x ≤
      preview (allocate healthy roots x) key + assigned healthy roots y := by
  exact allocate_preview_assigned healthy roots x y key
    (part_growth _ _ _ _ order (totalEligible_le healthy roots)).1

end Inv50.Distribution
