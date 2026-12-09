import Cohort

/-! INV-61 on main `4e35331bcc`: one fixed collateral fee award to the repair-auction cohort,
claimed by the remaining winning bids in any order, over the `claim` step bound to
`SecurityPoolCapitalRepairAuctionDelegate.claimBid` and the preview bound to
`previewRepairAuctionPositions` (lines 134-172).

The award `award` is what the cohort position holds when the first of these claims collects
it. No further fee accrues during the comparison, so every later claim collects zero. -/

namespace Inv22Current

/-- `previewRepairAuctionPositions`: the accumulator a claim would reach if it collected the
    cohort's `pending` fees now, times the bid's lots, rounded down. -/
def preview (c : Cohort) (pending lots : Nat) : Nat :=
  lots * (if pending ≠ 0 then c.feesPerLot + (pending * scale + c.remainder) / c.remainingLots
          else c.feesPerLot) / scale

/-- The accumulator after the award. -/
def awarded (c : Cohort) (award : Nat) : Nat := (accrue c award).feesPerLot

/-- The remaining winning bids claimed in the order `lots`, the first collecting the award. -/
def awardEvents (award : Nat) : List Nat → List (Nat × Nat)
  | [] => []
  | first :: rest => (first, award) :: rest.map (fun lots => (lots, 0))

/-- A preview read immediately before a claim equals that claim's payment, when the preview's
    pending fees are the fees the claim collects. -/
theorem preview_is_payment (c : Cohort) (pending lots : Nat) :
    preview c pending lots = (claim c lots pending).2 := by
  unfold preview claim
  split <;> rfl

private theorem quiet_run (c : Cohort) (lots : List Nat) :
    (run c (lots.map (fun l => (l, 0)))).2 = lots.map (fun l => l * c.feesPerLot / scale) ∧
      (run c (lots.map (fun l => (l, 0)))).1.feesPerLot = c.feesPerLot := by
  induction lots generalizing c with
  | nil => exact ⟨rfl, rfl⟩
  | cons l rest ih =>
    obtain ⟨payments, accumulator⟩ := ih (claim c l 0).1
    have same : (claim c l 0).1.feesPerLot = c.feesPerLot := by simp [claim]
    rw [same] at payments accumulator
    refine ⟨?_, ?_⟩
    · simp only [List.map_cons, run]
      rw [payments]
      simp [claim]
    · simpa only [List.map_cons, run] using accumulator

/-- Each bid is paid its lots times the awarded accumulator, rounded down, whatever its place in
    the claim order. -/
theorem award_payments (c : Cohort) (award : Nat) (lots : List Nat) :
    (run c (awardEvents award lots)).2 = lots.map (fun l => l * awarded c award / scale) := by
  cases lots with
  | nil => rfl
  | cons first rest =>
    obtain ⟨payments, _⟩ := quiet_run (claim c first award).1 rest
    have accumulator : (claim c first award).1.feesPerLot = awarded c award := by
      rw [claim_eq]; rfl
    rw [accumulator] at payments
    simp only [awardEvents, run, List.map_cons]
    rw [payments, claim_eq]
    rfl

/-- The multiset of payments is the same for every claim order. -/
theorem order_independent (c : Cohort) (award : Nat) (lots others : List Nat)
    (reordered : lots.Perm others) :
    (run c (awardEvents award lots)).2.Perm (run c (awardEvents award others)).2 := by
  rw [award_payments, award_payments]
  exact reordered.map _

/-- After any claimed prefix, the preview of the next bid, reading the award as pending before
    the first claim and nothing afterwards, is that bid's payment. -/
theorem preview_before_each_claim (c : Cohort) (award : Nat) (claimed : List Nat) (lots : Nat) :
    preview (run c (awardEvents award claimed)).1 (if claimed = [] then award else 0) lots =
      lots * awarded c award / scale := by
  cases claimed with
  | nil =>
    rw [ite_eq_left rfl]
    unfold preview awarded accrue
    split <;> rfl
  | cons first rest =>
    obtain ⟨_, accumulator⟩ := quiet_run (claim c first award).1 rest
    have first_accumulator : (claim c first award).1.feesPerLot = awarded c award := by
      rw [claim_eq]; rfl
    rw [ite_eq_right (List.cons_ne_nil _ _)]
    simp only [awardEvents, run]
    unfold preview
    rw [ite_eq_right (by simp), accumulator, first_accumulator]

/-- Claiming every remaining winning bid after the award: the payments and the final unallocated
    balance account for the award and the prior balance exactly, and what stays unallocated is
    the carried remainder plus less than one attoETH per payment (INV-22's dust). -/
theorem award_shortfall (installed : Nat) (c : Cohort) (dust award : Nat) (lots : List Nat)
    (cover : Covers c dust) (lotsBound : c.remainingLots ≤ installed)
    (remBound : c.remainder < installed) (positive : ∀ l ∈ lots, 0 < l)
    (allClaimed : lots.sum = c.remainingLots) :
    (run c (awardEvents award lots)).2.sum + (run c (awardEvents award lots)).1.unallocated =
        c.unallocated + (if lots = [] then 0 else award) ∧
      ∃ dust', scale * (run c (awardEvents award lots)).1.unallocated =
          (run c (awardEvents award lots)).1.remainder + dust' ∧
        dust' ≤ dust + lots.length * (scale - 1) ∧
        (run c (awardEvents award lots)).1.remainder < installed := by
  have firsts : ((awardEvents award lots).map Prod.fst) = lots := by
    cases lots with
    | nil => rfl
    | cons first rest => simp [awardEvents, Function.comp_def]
  have zeros : ∀ l : List Nat, (l.map (fun _ => (0 : Nat))).sum = 0 := by
    intro l; induction l with
    | nil => rfl
    | cons _ _ ih => simp [ih]
  have seconds : ((awardEvents award lots).map Prod.snd).sum = if lots = [] then 0 else award := by
    cases lots with
    | nil => rfl
    | cons first rest => simp [awardEvents, Function.comp_def, zeros]
  have count : (awardEvents award lots).length = lots.length := by
    cases lots with
    | nil => rfl
    | cons first rest => simp [awardEvents]
  obtain ⟨dust', cover', bound', total, remaining, rem, _⟩ :=
    run_covers installed (awardEvents award lots) c dust cover lotsBound remBound
      (by
        intro e he
        cases lots with
        | nil => simp [awardEvents] at he
        | cons first rest =>
          simp only [awardEvents, List.mem_cons, List.mem_map] at he
          rcases he with rfl | ⟨l, hl, rfl⟩
          · exact positive first (by simp)
          · exact positive l (by simp [hl]))
      (by rw [firsts, allClaimed]; exact Nat.le_refl _)
  rw [firsts, allClaimed, Nat.sub_self] at remaining
  refine ⟨by rw [total, seconds], dust', ?_, by rw [count] at bound'; exact bound', rem⟩
  unfold Covers at cover'
  rw [remaining, Nat.zero_mul, Nat.zero_add] at cover'
  exact cover'

#print axioms preview_is_payment
#print axioms award_payments
#print axioms order_independent
#print axioms preview_before_each_claim
#print axioms award_shortfall

end Inv22Current
