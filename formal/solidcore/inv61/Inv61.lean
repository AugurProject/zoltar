import Inv61Source

namespace Inv61

inductive Tree where
  | empty
  | node (left right : Tree) (lots pending owned : Nat)
  deriving Repr

open Tree

def weight : Tree → Nat
  | empty => 0
  | node l r lots _ _ => weight l + lots + weight r

def credit (t : Tree) (amount : Nat) : Tree :=
  match t with
  | empty => empty
  | node l r lots pending owned => node l r lots (pending + amount) owned

def split (l r : Tree) (lots pending owned : Nat) : Tree × Nat × Tree :=
  let (leftFee, ownFee, rightFee) := partition pending (weight l) lots (weight l + lots + weight r)
  (credit l leftFee, owned + ownFee, credit r rightFee)

-- A path in the frozen tree identifies a bid. False goes left, true right.
def preview : Tree → List Bool → Nat
  | empty, _ => 0
  | node l r lots pending owned, path =>
    let (left, own, right) := split l r lots pending owned
    match path with
    | [] => own
    | false :: tail => preview left tail
    | true :: tail => preview right tail

def detach : Tree → List Bool → Nat × Tree
  | empty, _ => (0, empty)
  | node l r lots pending owned, path =>
    let (left, own, right) := split l r lots pending owned
    match path with
    | [] => (own, node left right 0 0 0)
    | false :: tail =>
      let (award, rest) := detach left tail
      (award, node rest right lots 0 own)
    | true :: tail =>
      let (award, rest) := detach right tail
      (award, node left rest lots 0 own)
termination_by _ path => path.length

@[simp] theorem credit_zero (t : Tree) : credit t 0 = t := by
  cases t <;> simp [credit]

@[simp] theorem split_zero (l r : Tree) (lots owned : Nat) :
    split l r lots 0 owned = (l, owned, r) := by
  simp [split, partition]

theorem detach_pays_preview (t : Tree) (path : List Bool) :
    (detach t path).1 = preview t path := by
  induction path generalizing t with
  | nil => cases t <;> simp [detach, preview]
  | cons side tail ih =>
    cases t with
    | empty => simp [detach, preview]
    | node l r lots pending owned =>
      cases side <;> simp [detach, preview, ih]

theorem detach_preserves_other (t : Tree) (path other : List Bool) (different : path ≠ other) :
    preview (detach t path).2 other = preview t other := by
  induction path generalizing t other with
  | nil =>
    cases t with
    | empty => simp [detach, preview]
    | node l r lots pending owned =>
      cases other with
      | nil => exact False.elim (different rfl)
      | cons side tail => cases side <;> simp [detach, preview]
  | cons side tail ih =>
    cases t with
    | empty => simp [detach, preview]
    | node l r lots pending owned =>
      cases other with
      | nil => cases side <;> simp [detach, preview]
      | cons next rest =>
        have tails : side = next → tail ≠ rest := by
          intro same eq
          exact different (by rw [same, eq])
        cases side <;> cases next <;> simp [detach, preview, ih, tails]

def after (t : Tree) (earlier : List (List Bool)) : Tree :=
  earlier.foldl (fun tree path => (detach tree path).2) t

theorem preview_after (t : Tree) (earlier : List (List Bool)) (path : List Bool)
    (unclaimed : path ∉ earlier) : preview (after t earlier) path = preview t path := by
  induction earlier generalizing t with
  | nil => rfl
  | cons first tail ih =>
    have absent : path ≠ first ∧ path ∉ tail := by simpa using unclaimed
    exact (ih _ absent.2).trans (detach_preserves_other t first path (Ne.symm absent.1))

theorem fixed_award (t : Tree) (award : Nat) (earlier : List (List Bool))
    (path : List Bool) (unclaimed : path ∉ earlier) :
    (detach (after (credit t award) earlier) path).1 = preview (credit t award) path :=
  (detach_pays_preview _ _).trans (preview_after _ _ _ unclaimed)

theorem partition_conserves (budget left own right : Nat) (positive : 0 < left + own + right) :
    let (l, o, r) := partition budget left own (left + own + right)
    l + o + r = budget := by
  have monotone : budget * left / (left + own + right) ≤
      budget * (left + own) / (left + own + right) :=
    Nat.div_le_div_right (Nat.mul_le_mul_left _ (Nat.le_add_right _ _))
  have bounded : budget * (left + own) / (left + own + right) ≤ budget := by
    apply Nat.lt_succ_iff.mp
    apply (Nat.div_lt_iff_lt_mul positive).2
    calc
      budget * (left + own) ≤ budget * (left + own + right) :=
        Nat.mul_le_mul_left _ (Nat.le_add_right _ _)
      _ < (budget + 1) * (left + own + right) := Nat.mul_lt_mul_of_pos_right (by omega) positive
  simp only [partition]
  omega

theorem only_left (budget lots : Nat) (positive : 0 < lots) :
    partition budget lots 0 lots = (budget, 0, 0) := by
  simp [partition, Nat.mul_div_cancel _ positive]

theorem only_own (budget lots : Nat) (positive : 0 < lots) :
    partition budget 0 lots lots = (0, budget, 0) := by
  simp [partition, Nat.mul_div_cancel _ positive]

theorem only_right (budget lots : Nat) :
    partition budget 0 0 lots = (0, 0, budget) := by
  simp [partition]

-- A zero-weight branch cannot receive a positive slice of a nonempty split.
theorem zero_weight_gets_zero (budget left own right : Nat) (positive : 0 < left + own + right) :
    let (l, o, r) := partition budget left own (left + own + right)
    (left = 0 → l = 0) ∧ (own = 0 → o = 0) ∧ (right = 0 → r = 0) := by
  refine ⟨?_, ?_, ?_⟩
  · intro h
    simp [h]
  · intro h
    simp [h]
  · intro h
    simp [h] at positive
    simp [h, Nat.mul_div_cancel _ positive]

-- Route to the only positive weight. Fees already owned at other nodes
-- cannot contribute to this path's award.
inductive Sole : Tree → List Bool → Prop where
  | here (positive : 0 < lots) (left : weight l = 0) (right : weight r = 0) :
      Sole (node l r lots pending owned) []
  | left (winner : Sole l path) (positive : 0 < weight l) (right : weight r = 0) :
      Sole (node l r 0 pending owned) (false :: path)
  | right (winner : Sole r path) (positive : 0 < weight r) (left : weight l = 0) :
      Sole (node l r 0 pending owned) (true :: path)

def pathBudget : Tree → List Bool → Nat
  | empty, _ => 0
  | node _ _ _ pending owned, [] => pending + owned
  | node l _ _ pending _, false :: tail => pending + pathBudget l tail
  | node _ r _ pending _, true :: tail => pending + pathBudget r tail

theorem credit_node (l r : Tree) (lots pending owned amount : Nat) :
    credit (node l r lots pending owned) amount = node l r lots (pending + amount) owned := rfl

theorem final_winner (t : Tree) (path : List Bool) (sole : Sole t path) (extra : Nat) :
    (detach (credit t extra) path).1 = extra + pathBudget t path := by
  simp only [detach_pays_preview]
  induction sole generalizing extra with
  | here positive left right =>
    simp [credit, preview, split, left, right, only_own _ _ positive, pathBudget]
    omega
  | left _ positive right ih =>
    simp only [credit_node, preview, split, right, Nat.add_zero, only_left _ _ positive,
      credit_zero, ih, pathBudget]
    omega
  | right _ _ left ih =>
    simp only [credit_node, preview, split, left, Nat.zero_add, only_right,
      credit_zero, ih, pathBudget]
    omega

-- The sum includes both kinds of balance at every node.
def totalFees : Tree → Nat
  | empty => 0
  | node l r _ pending owned => totalFees l + pending + owned + totalFees r

def FeeInvariant : Tree → Prop
  | empty => True
  | node l r lots pending owned =>
    FeeInvariant l ∧ FeeInvariant r ∧
    (weight l + lots + weight r = 0 → pending = 0) ∧ (lots = 0 → owned = 0)

def liveLots : Tree → List Bool → Nat
  | empty, _ => 0
  | node _ _ lots _ _, [] => lots
  | node l _ _ _ _, false :: tail => liveLots l tail
  | node _ r _ _ _, true :: tail => liveLots r tail

@[simp] theorem weight_credit (t : Tree) (amount : Nat) :
    weight (credit t amount) = weight t := by
  cases t <;> rfl

@[simp] theorem liveLots_credit (t : Tree) (amount : Nat) (path : List Bool) :
    liveLots (credit t amount) path = liveLots t path := by
  cases t <;> cases path with
  | nil => rfl
  | cons side tail => cases side <;> rfl

theorem credit_balances (t : Tree) (amount : Nat) (inv : FeeInvariant t)
    (eligible : weight t = 0 → amount = 0) :
    FeeInvariant (credit t amount) ∧ totalFees (credit t amount) = totalFees t + amount := by
  cases t with
  | empty => simp [credit, FeeInvariant, totalFees, eligible rfl]
  | node l r lots pending owned =>
    rcases inv with ⟨hl, hr, hp, ho⟩
    refine ⟨⟨hl, hr, ?_, ho⟩, ?_⟩
    · intro hz
      simp [hp hz, eligible hz]
    · simp [credit, totalFees]
      omega

theorem split_balances (l r : Tree) (lots pending owned : Nat)
    (inv : FeeInvariant (node l r lots pending owned))
    (positive : 0 < weight l + lots + weight r) :
    let (left, own, right) := split l r lots pending owned
    FeeInvariant left ∧ FeeInvariant right ∧ (lots = 0 → own = 0) ∧
    totalFees left + own + totalFees right = totalFees (node l r lots pending owned) := by
  rcases inv with ⟨hl, hr, _, ho⟩
  have zero := zero_weight_gets_zero pending (weight l) lots (weight r) positive
  have sum := partition_conserves pending (weight l) lots (weight r) positive
  rcases eq : partition pending (weight l) lots (weight l + lots + weight r) with
    ⟨leftFee, ownFee, rightFee⟩
  rw [eq] at zero sum
  obtain ⟨zeroLeft, zeroOwn, zeroRight⟩ := zero
  obtain ⟨leftInv, leftTotal⟩ := credit_balances l leftFee hl zeroLeft
  obtain ⟨rightInv, rightTotal⟩ := credit_balances r rightFee hr zeroRight
  simp only [split, eq]
  refine ⟨leftInv, rightInv, ?_, ?_⟩
  · intro hz
    simp [ho hz, zeroOwn hz]
  · simp only [leftTotal, rightTotal, totalFees]
    omega

theorem liveLots_le_weight (t : Tree) (path : List Bool) : liveLots t path ≤ weight t := by
  induction path generalizing t with
  | nil => cases t <;> simp [liveLots, weight] <;> omega
  | cons side tail ih =>
    cases t with
    | empty => simp [liveLots, weight]
    | node l r lots pending owned =>
      have hl := ih l
      have hr := ih r
      cases side <;> simp [liveLots, weight] <;> omega

theorem detach_balances (t : Tree) (path : List Bool) (inv : FeeInvariant t)
    (valid : 0 < liveLots t path) :
    FeeInvariant (detach t path).2 ∧
    (detach t path).1 + totalFees (detach t path).2 = totalFees t ∧
    weight (detach t path).2 + liveLots t path = weight t := by
  induction path generalizing t with
  | nil =>
    cases t with
    | empty => simp [liveLots] at valid
    | node l r lots pending owned =>
      simp only [liveLots] at valid
      have balanced := split_balances l r lots pending owned inv (by omega)
      rcases eq : partition pending (weight l) lots (weight l + lots + weight r) with
        ⟨leftFee, ownFee, rightFee⟩
      simp only [split, eq] at balanced
      obtain ⟨hl, hr, _, hsum⟩ := balanced
      simp only [detach, split, eq, FeeInvariant, totalFees, weight, weight_credit, liveLots]
      simp only [totalFees] at hsum
      exact ⟨⟨hl, hr, fun _ => trivial, fun _ => trivial⟩, by omega, by omega⟩
  | cons side tail ih =>
    cases t with
    | empty => simp [liveLots] at valid
    | node l r lots pending owned =>
      have positive := liveLots_le_weight (node l r lots pending owned) (side :: tail)
      have balanced := split_balances l r lots pending owned inv (by simp only [weight] at positive; omega)
      rcases eq : partition pending (weight l) lots (weight l + lots + weight r) with
        ⟨leftFee, ownFee, rightFee⟩
      simp only [split, eq] at balanced
      obtain ⟨hl, hr, ho, hsum⟩ := balanced
      simp only [totalFees] at hsum
      cases side
      · obtain ⟨hInv, hFees, hWeight⟩ :=
          ih (credit l leftFee) hl (by simpa only [liveLots_credit, liveLots] using valid)
        simp only [weight_credit, liveLots_credit] at hWeight
        simp only [detach, split, eq, FeeInvariant, totalFees, weight, weight_credit, liveLots]
        exact ⟨⟨hInv, hr, fun _ => trivial, ho⟩, by omega, by omega⟩
      · obtain ⟨hInv, hFees, hWeight⟩ :=
          ih (credit r rightFee) hr (by simpa only [liveLots_credit, liveLots] using valid)
        simp only [weight_credit, liveLots_credit] at hWeight
        simp only [detach, split, eq, FeeInvariant, totalFees, weight, weight_credit, liveLots]
        exact ⟨⟨hl, hInv, fun _ => trivial, ho⟩, by omega, by omega⟩

theorem zero_weight_zero_fees (t : Tree) (inv : FeeInvariant t) (zero : weight t = 0) :
    totalFees t = 0 := by
  induction t with
  | empty => rfl
  | node l r lots pending owned ihl ihr =>
    obtain ⟨hl, hr, hp, ho⟩ := inv
    simp only [weight] at zero
    simp [totalFees, ihl hl (by omega), ihr hr (by omega), hp zero, ho (by omega)]

def FeesCleared : Tree → Prop
  | empty => True
  | node l r _ pending owned => pending = 0 ∧ owned = 0 ∧ FeesCleared l ∧ FeesCleared r

theorem feesCleared_of_total_zero (t : Tree) (zero : totalFees t = 0) : FeesCleared t := by
  induction t with
  | empty => trivial
  | node l r lots pending owned ihl ihr =>
    simp only [totalFees] at zero
    exact ⟨by omega, by omega, ihl (by omega), ihr (by omega)⟩

theorem sole_liveLots (t : Tree) (path : List Bool) (sole : Sole t path) :
    0 < liveLots t path ∧ liveLots t path = weight t := by
  induction sole with
  | here positive hl hr => simp [liveLots, weight, hl, hr, positive]
  | left _ _ hr ih => simpa [liveLots, weight, hr] using ih
  | right _ _ hl ih => simpa [liveLots, weight, hl] using ih

theorem final_removal_drains_fees (t : Tree) (path : List Bool) (sole : Sole t path)
    (inv : FeeInvariant t) (extra : Nat) :
    let result := detach (credit t extra) path
    result.1 = totalFees t + extra ∧ FeesCleared result.2 := by
  obtain ⟨valid, allLots⟩ := sole_liveLots t path sole
  have positive := allLots ▸ valid
  obtain ⟨creditedInv, creditedFees⟩ := credit_balances t extra inv (by omega)
  obtain ⟨restInv, fees, lots⟩ :=
    detach_balances (credit t extra) path creditedInv (by simpa using valid)
  simp only [weight_credit, liveLots_credit, allLots] at lots
  have drained := zero_weight_zero_fees _ restInv (by omega)
  exact ⟨by omega, feesCleared_of_total_zero _ drained⟩

#print axioms fixed_award
#print axioms partition_conserves
#print axioms zero_weight_gets_zero
#print axioms final_winner
#print axioms detach_balances
#print axioms final_removal_drains_fees

end Inv61
