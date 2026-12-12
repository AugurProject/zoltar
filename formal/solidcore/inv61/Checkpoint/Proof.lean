import Proof

namespace Checkpoint

open Inv22
variable {s initial a b : Delivery.Reads}

private theorem left_mono (l r : IndexFees.Tree) {a b : Nat} (h : a ≤ b) :
    IndexFees.leftPart l r a ≤ IndexFees.leftPart l r b :=
  Nat.div_le_div_right (Nat.mul_le_mul_right _ h)

private theorem right_mono (l r : IndexFees.Tree) {a b : Nat} (h : a ≤ b) :
    a - IndexFees.leftPart l r a ≤ b - IndexFees.leftPart l r b := by
  let k := IndexFees.weight l
  let total := k + IndexFees.weight r
  change a - a * k / total ≤ b - b * k / total
  by_cases positive : 0 < total
  · have bound : b * k ≤ a * k + total * (b - a) := by
      have split : b = a + (b - a) := by omega
      calc
        b * k = a * k + (b - a) * k := by
          conv => lhs; rw [split, Nat.add_mul]
        _ ≤ _ := by
          rw [Nat.mul_comm total]
          exact Nat.add_le_add_left (Nat.mul_le_mul_left _ (Nat.le_add_right _ _)) _
    have divBound := Nat.div_le_div_right (c := total) bound
    rw [Nat.add_mul_div_left _ _ positive] at divBound
    omega
  · have zero : total = 0 := by omega
    simpa [zero] using h

/-- One successful fee allocation, projected to the final tag additions.
    Each addition is the sum of successful _addFees writes at that node. -/
inductive Tags : IndexFees.Tree → IndexFees.Tree → Prop where
  | leaf : Tags (.leaf leafId weight fee) (.leaf leafId weight (fee + extra))
  | branch : Tags l l' → Tags r r' →
      Tags (.branch l r fee) (.branch l' r' (fee + extra))

private theorem Tags.weight (writes : Tags before after) :
    IndexFees.weight before = IndexFees.weight after := by
  induction writes with
  | leaf => rfl
  | branch _ _ left right => simp [IndexFees.weight, left, right]

private def balance (id : Nat) (book : List (Nat × Nat)) : Nat :=
  (book.filterMap (fun (leaf, fee) => if leaf = id then some fee else none)).sum

private theorem balance_append (id : Nat) (a b : List (Nat × Nat)) :
    balance id (a ++ b) = balance id a + balance id b := by
  simp [balance]

private theorem Tags.balance_le (writes : Tags before after) (id : Nat)
    {a b : Nat} (carry : a ≤ b) :
    balance id (IndexFees.book before a) ≤ balance id (IndexFees.book after b) := by
  induction writes generalizing a b with
  | @leaf leaf k fee extra =>
    by_cases same : leaf = id <;> simp [balance, IndexFees.book, same] <;> omega
  | @branch l l' r r' fee extra lw rw left right =>
    have budget : fee + a ≤ fee + extra + b := by omega
    have parts : ∀ x, IndexFees.leftPart l' r' x = IndexFees.leftPart l r x := by
      intro x
      simp [IndexFees.leftPart, ← lw.weight, ← rw.weight]
    simp only [IndexFees.book, balance_append, parts]
    exact Nat.add_le_add (left (left_mono l r budget)) (right (right_mono l r budget))

inductive Allocation : List IndexFees.Tree → List IndexFees.Tree → Prop where
  | nil : Allocation [] []
  | cons : Tags before after → Allocation bs as' → Allocation (before :: bs) (after :: as')

theorem Allocation.pending_le (writes : Allocation before after) (id : Nat) :
    Delivery.pendingAt before id ≤ Delivery.pendingAt after id := by
  by_cases absent : id = 0
  · simp [Delivery.pendingAt, absent]
  simp only [Delivery.pendingAt, ite_eq_right absent]
  change balance id _ ≤ balance id _
  induction writes with
  | nil => exact Nat.le_refl _
  | cons head _ tail =>
    simp only [List.flatMap_cons, balance_append]
    exact Nat.add_le_add (head.balance_le id (Nat.le_refl 0)) tail

/-- Services may credit at the stale-price stop, then at the holding-fee
    checkpoint. The two vesting streams fund one final allocation. Omitted
    stages and early returns have identical forests. -/
inductive Accounting : List IndexFees.Tree → List IndexFees.Tree → Prop where
  | skipped : Accounting forest forest
  | completed : Allocation before stopped → Allocation stopped timed →
      Allocation timed vested → Accounting before vested

def afterAccounting (s : Delivery.Reads) (forest : List IndexFees.Tree) : Delivery.Reads :=
  {s with forest}

def cohortCredit (s : Delivery.Reads) (forest : List IndexFees.Tree) : Nat :=
  Delivery.pendingAt forest s.cohortId - Delivery.pendingAt s.forest s.cohortId

theorem accounting_accrues (frame : Accounting s.forest forest) :
    (afterAccounting s forest).order = ClaimOrder.accrue s.order (cohortCredit s forest) := by
  have monotone : Delivery.pendingAt s.forest s.cohortId ≤ Delivery.pendingAt forest s.cohortId := by
    cases frame with
    | skipped => exact Nat.le_refl _
    | completed stop timed vested =>
      exact Nat.le_trans (stop.pending_le _) (Nat.le_trans (timed.pending_le _) (vested.pending_le _))
  simp [afterAccounting, Delivery.Reads.order, ClaimOrder.accrue, cohortCredit]
  omega

/-- Project the public earnedAttoEth field for a matched adapter and bid.
    The public delegate leaves it zero for a loser or marked bid. -/
noncomputable def publicPreview (s : Delivery.Reads) (path : Path) : Nat :=
  open Classical in
  if s.marked path then 0 else Inv22.preview s.cohort path

private theorem public_live (s : Delivery.Reads) (path : Path)
    (fresh : ¬ s.marked path) (live : 0 < Inv61.liveLots s.engine path) :
    publicPreview s path = Inv61.preview (ClaimOrder.effective s.order) path := by
  simp [publicPreview, fresh, Inv22.preview, Delivery.Reads.cohort,
    ClaimOrder.effective, Delivery.Reads.order, Nat.ne_of_gt live]

/-- At each accounting boundary observe the original and updated index books.
    A fixed-award prefix only uses accounting frames whose measured cohort
    increment is zero, even when some of their other tags increased. -/
inductive FixedPrefix (book : ClaimOrder.Snapshot) (start : ClaimOrder.State) :
    ClaimOrder.State → Prop where
  | nil : FixedPrefix book start start
  | materialization : FixedPrefix book start before → ClaimOrder.Step book before after result →
      FixedPrefix book start after
  | accounting (s : Delivery.Reads) (forest : List IndexFees.Tree) :
      FixedPrefix book start s.order → Accounting s.forest forest →
      cohortCredit s forest = 0 → FixedPrefix book start (afterAccounting s forest).order

theorem FixedPrefix.claimOrder (prefixTrace : FixedPrefix book start current) :
    ClaimOrder.Prefix book start current := by
  induction prefixTrace with
  | nil => exact .nil
  | materialization _ step ih => exact .next ih step
  | accounting s forest _ frame zero ih =>
    rw [accounting_accrues frame, zero]
    simpa [ClaimOrder.accrue] using ih

/-- Success at the local auction-specific booking gives the checked bound.
    The argument is the bidder's balance after ordinary settlement. -/
private theorem booking_fits (s : Delivery.Reads) (credit : ClaimOrder.Credit)
    (booked : (do
      let settled ← Inv22.Source.settleFee (s.earnings credit.owner.val).booked
        (s.earnings credit.owner.val).pending
      Inv22.Source.award settled credit.amount) = some written) :
    (s.earnings credit.owner.val).booked + (s.earnings credit.owner.val).pending +
      credit.amount < Inv62.limit := by
  unfold Inv22.Source.settleFee Inv22.Source.award Inv62.add at booked
  split at booked <;> simp_all
  omega

theorem fixed_claim
    (prefixTrace : FixedPrefix book initial.order s.order)
    (step : ClaimOrder.Step book s.order next (some credit))
    (booked : (do
      let settled ← Inv22.Source.settleFee (s.earnings credit.owner.val).booked
        (s.earnings credit.owner.val).pending
      Inv22.Source.award settled credit.amount) = some written) :
    Delivery.ownerOf book credit.path = credit.owner.val ∧
    credit.amount = publicPreview initial credit.path ∧
    credit.amount = publicPreview s credit.path ∧
    written = (Delivery.awardLedger s credit credit.owner.val).booked ∧
    written = (s.earnings credit.owner.val).booked + (s.earnings credit.owner.val).pending +
      credit.amount ∧
    credit.amount = (Delivery.selected s credit.path).1 ∧
    next.engine = (Delivery.selected s credit.path).2 ∧ next.indexFees = 0 := by
  have trace := prefixTrace.claimOrder
  obtain ⟨_, value, fresh, live, immediate, _⟩ := ClaimOrder.epoch_claim trace step
  obtain ⟨_, _, _, old⟩ := ClaimOrder.prefix_inputs trace
  have initialFresh : ¬ initial.marked credit.path := fun h => fresh (old _ h)
  have initialLive : 0 < Inv61.liveLots initial.engine credit.path := by
    have same := ClaimOrder.fresh_live trace credit.path fresh
    exact same ▸ live
  obtain ⟨owner, _, removed, _, engine, clear, _⟩ := Delivery.committed_operands step
  obtain ⟨_, posted, _⟩ := Delivery.committed_booking step (booking_fits s credit booked)
  have write := Option.some.inj (booked.symm.trans posted)
  exact ⟨owner, (public_live initial _ initialFresh initialLive).symm ▸ value,
    (public_live s _ fresh live).symm ▸ immediate, write,
    by simpa [Delivery.awardLedger, ← removed] using write, removed, engine, clear⟩

theorem two_orders
    (left : FixedPrefix book initial.order a.order)
    (right : FixedPrefix book initial.order b.order)
    (claim₁ : ClaimOrder.Step book a.order next₁ (some credit₁))
    (claim₂ : ClaimOrder.Step book b.order next₂ (some credit₂))
    (same : credit₁.path = credit₂.path) :
    credit₁.owner = credit₂.owner ∧ credit₁.amount = credit₂.amount := by
  obtain ⟨owner₁, amount₁, _⟩ := ClaimOrder.epoch_claim left.claimOrder claim₁
  obtain ⟨owner₂, amount₂, _⟩ := ClaimOrder.epoch_claim right.claimOrder claim₂
  rw [same, owner₂] at owner₁
  exact ⟨Option.some.inj owner₁.symm, by rw [amount₁, amount₂, same]⟩

/-- The immediate removal leaves every surviving bid's fixed credit intact.
    Later accounting uses the reduced eligibility weights, regardless of award size. -/
theorem surviving_credit {before remaining : Delivery.Reads}
    (first : ClaimOrder.Step book before.order remaining.order (some removed))
    (other : Path) (different : other ≠ removed.path) :
    Inv61.liveLots remaining.engine other = Inv61.liveLots before.engine other ∧
    Inv61.preview (ClaimOrder.effective remaining.order) other =
      Inv61.preview (ClaimOrder.effective before.order) other := by
  obtain ⟨tree, clear, _⟩ := ClaimOrder.committed_winner_remaining first
  constructor
  · change Inv61.liveLots remaining.order.engine other = _
    rw [tree, ClaimOrder.detach_eligibility, ite_eq_right (Ne.symm different)]
    simp [ClaimOrder.effective, Delivery.Reads.order]
  · simp only [ClaimOrder.effective, clear, Inv61.credit_zero, tree]
    exact Inv61.detach_preserves_other _ _ _ (Ne.symm different)

theorem later_claim {before remaining current : Delivery.Reads}
    (first : ClaimOrder.Step book before.order remaining.order (some removed))
    (frame : Accounting remaining.forest forest)
    (positive : 0 < cohortCredit remaining forest)
    (prefixTrace : FixedPrefix book (afterAccounting remaining forest).order current.order)
    (claim : ClaimOrder.Step book current.order next (some credit)) :
    credit.path ≠ removed.path ∧
    Inv61.liveLots (afterAccounting remaining forest).engine removed.path = 0 ∧
    publicPreview (afterAccounting remaining forest) removed.path = 0 ∧
    credit.amount = publicPreview (afterAccounting remaining forest) credit.path ∧
    credit.amount = Inv61.preview (Inv61.credit (Delivery.selected before removed.path).2
      (cohortCredit remaining forest)) credit.path := by
  have accrues := accounting_accrues frame
  have trace := prefixTrace.claimOrder
  have fixedTrace := trace
  rw [accrues] at trace
  obtain ⟨_, value, fresh, live, _, _⟩ := ClaimOrder.epoch_claim fixedTrace claim
  obtain ⟨_, _, _, old⟩ := ClaimOrder.prefix_inputs fixedTrace
  have initialLive := ClaimOrder.fresh_live fixedTrace credit.path fresh
  have surviving : 0 < Inv61.weight remaining.engine :=
    Nat.lt_of_lt_of_le (initialLive ▸ live) (Inv61.liveLots_le_weight _ credit.path)
  obtain ⟨different, _, _, _, _, amount, _⟩ :=
    ClaimOrder.later_epoch_claim first positive surviving trace claim
  obtain ⟨_, _, _, _, engine, _, marked⟩ := Delivery.committed_operands first
  refine ⟨different, ?_, ?_, ?_, by simpa [Delivery.selected, ClaimOrder.remove_projection] using amount⟩
  · change Inv61.liveLots remaining.order.engine removed.path = 0
    rw [engine]
    simp [Delivery.selected, ClaimOrder.remove_projection, ClaimOrder.detach_eligibility]
  · exact ite_eq_left (show (afterAccounting remaining forest).marked removed.path from marked)
  · rw [public_live (afterAccounting remaining forest) _ (fun h => fresh (old _ h))
      (initialLive ▸ live)]
    exact value

private def firstOwner : ClaimOrder.Address := ⟨7, by decide⟩
private def secondOwner : ClaimOrder.Address := ⟨8, by decide⟩
private def bids : ClaimOrder.Snapshot :=
  .bid .empty (.bid .empty .empty secondOwner 1 false 0 0) firstOwner 1 false 0 0

private def opening : Delivery.Reads :=
  ⟨[.branch (.leaf 1 2 5) (.leaf 2 1 0) 0], fun owner => if owner = 7 then ⟨2, 0, 0⟩ else ⟨0, 0, 0⟩,
    1, ClaimOrder.project 2 bids, fun _ => False, 0, 0, fun _ => 0⟩

private def ordinaryOnly : List IndexFees.Tree :=
  [.branch (.leaf 1 2 5) (.leaf 2 1 4) 0]

private def neutral := afterAccounting opening ordinaryOnly

private def remaining : Delivery.Reads :=
  { neutral with forest := [.branch (.leaf 1 1 0) (.leaf 2 2 0) 0]
                 accounts := fun owner => if owner = 7 then ⟨2, 6, 0⟩ else ⟨0, 0, 0⟩
                 engine := .node .empty (.node .empty .empty 1 3 0) 0 0 0
                 marked := fun p => p = [] }

private def laterForest : List IndexFees.Tree :=
  [.branch (.leaf 1 1 0) (.leaf 2 2 0) 17]

private def later := afterAccounting remaining laterForest

/-- Four units reach another owner before the first removal. Seventeen units
    arrive later at a shared index branch, and only five reach the cohort. -/
theorem fixture :
    Accounting opening.forest ordinaryOnly ∧
    FixedPrefix bids opening.order neutral.order ∧
    ClaimOrder.Step bids neutral.order remaining.order (some ⟨[], firstOwner, 2⟩) ∧
    publicPreview opening [] = 2 ∧ publicPreview opening [true] = 3 ∧
    Accounting remaining.forest laterForest ∧ cohortCredit remaining laterForest = 5 ∧
    Inv22.preview remaining.cohort [true] = 3 ∧
    publicPreview later [true] = 8 ∧ (Delivery.selected later [true]).1 = 8 ∧
    publicPreview later [] = 0 := by
  have neutralFrame : Accounting opening.forest ordinaryOnly :=
    .completed (.cons (.branch (extra := 0) (.leaf (extra := 0)) (.leaf (extra := 4))) .nil)
      (.cons (.branch (extra := 0) (.leaf (extra := 0)) (.leaf (extra := 0))) .nil)
      (.cons (.branch (extra := 0) (.leaf (extra := 0)) (.leaf (extra := 0))) .nil)
  have laterFrame : Accounting remaining.forest laterForest :=
    .completed (.cons (.branch (extra := 0) (.leaf (extra := 0)) (.leaf (extra := 0))) .nil)
      (.cons (.branch (extra := 0) (.leaf (extra := 0)) (.leaf (extra := 0))) .nil)
      (.cons (.branch (extra := 17) (.leaf (extra := 0)) (.leaf (extra := 0))) .nil)
  refine ⟨neutralFrame, .accounting opening ordinaryOnly .nil neutralFrame rfl, ?_,
    ?_, ?_, laterFrame, rfl, ?_, ?_, ?_, ?_⟩
  · have live : 0 < Inv61.liveLots neutral.order.engine [] := by decide
    have step := ClaimOrder.Step.winner (book := bids) (owner := firstOwner)
      (by rfl : ClaimOrder.bidder bids [] = some firstOwner) (fun h => h) live
    rw [ClaimOrder.remove_projection, Inv61.detach_pays_preview] at step
    have post : ClaimOrder.winnerState neutral.order [] = remaining.order := by
      have removed : (ClaimOrder.removeFees (ClaimOrder.effective neutral.order) []).2 =
          remaining.engine := by
        rw [ClaimOrder.removeFees.eq_def]
        rfl
      simp only [ClaimOrder.winnerState, ClaimOrder.mark, removed]
      congr 1
      funext p
      exact or_false _
    exact post ▸ step
  · rw [public_live opening [] (fun h => h) (by decide)]
    rfl
  · rw [public_live opening [true] (fun h => h) (by decide)]
    rfl
  · rfl
  · rw [public_live later [true] (by simp [later, afterAccounting, remaining]) (by decide)]
    rfl
  · rw [Delivery.selected, ClaimOrder.remove_projection, Inv61.detach_pays_preview]
    rfl
  · simp [publicPreview, later, afterAccounting, remaining]

#print axioms fixed_claim
#print axioms two_orders
#print axioms surviving_credit
#print axioms later_claim
#print axioms fixture

end Checkpoint
