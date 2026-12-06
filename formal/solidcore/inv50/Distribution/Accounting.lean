import Allocation
import PurchaseAccounting
import PayoutProof

namespace Inv50.Distribution

def scale : Nat := 10^9

structure BookCash where
  cash : Nat
  units : Nat
  carry : Nat
  escrow : Nat

def BookCash.net (s : BookCash) := s.cash * scale - s.carry

/-- Aggregate funded fee-integral delta, converted once at the pre-charge index. -/
def BookCash.scaledCharge (s : BookCash) (weight : Nat) :=
  weight * s.net / s.units

def BookCash.accrue (s : BookCash) (fees : Nat) : BookCash :=
  let numerator := s.scaledCharge fees + s.carry
  let raw := numerator / scale
  ⟨s.cash - raw, s.units - fees, numerator % scale, s.escrow + raw⟩

/-- Other moves can share this carry, e.g. mint dust. -/
def BookCash.dust (s : BookCash) (dust : Nat) : BookCash :=
  let numerator := s.carry + dust
  let raw := numerator / scale
  { s with cash := s.cash - raw, carry := numerator % scale, escrow := s.escrow + raw }

def BookCash.collect (s : BookCash) : BookCash × Nat :=
  ({ s with escrow := 0 }, s.escrow)

theorem holding_converts (s : BookCash) (fees : Nat) :
    let next := s.accrue fees
    next.carry < scale ∧ (next.escrow - s.escrow) * scale + next.carry =
      s.scaledCharge fees + s.carry := by
  dsimp [BookCash.accrue]
  rw [Nat.add_sub_cancel_left, Nat.mul_comm]
  exact ⟨Nat.mod_lt _ (by decide), Nat.div_add_mod _ _⟩

/-- Starting with empty escrow, this is the exact raw comparison at one
    conversion. The incoming remainder participates before the floor. -/
theorem release_le_holding_iff (s : BookCash) (fees release : Nat) (empty : s.escrow = 0) :
    release ≤ ((s.accrue fees).collect).2 ↔ release * scale ≤ s.scaledCharge fees + s.carry := by
  simp only [BookCash.collect, BookCash.accrue, empty, Nat.zero_add]
  exact Nat.le_div_iff_mul_le (by decide)

open Inv08 Inv08.Current

theorem release_exact (h : Represents s history released) (forward : s.through ≤ t) :
    released + (checkpoint s t).2 = vested s history t := by
  have ⟨next, clock⟩ := checkpoint_represents h forward
  have eq := next.paid
  unfold vested at eq ⊢
  rw [clock] at eq
  have duration : (checkpoint s t).1.duration = s.duration := by
    unfold checkpoint
    split <;> rfl
  simpa only [duration] using eq

/-- Funding adds a numerator to the shared stream. The marginal whole-unit
    amount is the difference of the two cumulative floors. -/
theorem purchase_marginal (funded period fee t : Nat) (older : List Stream)
    (forward : funded ≤ t) (past : ∀ stream ∈ older, stream.fundedAt ≤ t) (positive : 0 < period) :
    let n := integral period t older - baseline older
    ((integral period t (older ++ [⟨funded, fee⟩]) -
      baseline (older ++ [⟨funded, fee⟩])) / period) - n / period =
      (n % period + fee * min (t - funded) period) / period := by
  dsimp
  rw [Inv50.Current.ordinaryContribution funded period fee t older forward past]
  generalize integral period t older - baseline older = n
  generalize fee * min (t - funded) period = added
  have eq : n + added = (n % period + added) + period * (n / period) := by
    have := Nat.div_add_mod n period
    omega
  have floors : (n + added) / period = (n % period + added) / period + n / period :=
    (congrArg (· / period) eq).trans (Nat.add_mul_div_left _ _ positive)
  exact (congrArg (· - n / period) floors).trans (Nat.add_sub_cancel _ _)

/-- An active checkpoint posts each holding collection independently and then
    posts the sum of the purchase and resolution releases in a single call. -/
def checkpointCredits (holding : List Nat) (purchase resolution : Nat) :=
  holding ++ [purchase + resolution]

def postAll (healthy : Nat → Bool) (roots : Roots) (credits : List Nat) : Roots :=
  credits.foldl (allocate healthy) roots

/-- Sum of the amounts allocated to the index, evaluated at the unchanged
    commitment and eligibility state. -/
def assignedTotal (healthy : Nat → Bool) (roots : Roots) (credits : List Nat) :=
  (credits.map (assigned healthy roots)).sum

theorem postAll_budget (healthy : Nat → Bool) (roots : Roots) (credits : List Nat) :
    stored (postAll healthy roots credits) = stored roots + assignedTotal healthy roots credits := by
  induction credits generalizing roots with
  | nil => simp [postAll, assignedTotal]
  | cons amount credits ih =>
    let next := allocate healthy roots amount
    have growth : RootGrowth roots next := by
      simpa only [allocate_zero] using allocate_growth (roots_refl roots) healthy (Nat.zero_le amount)
    have ⟨total, eligible⟩ := root_weights growth healthy
    have equal : assigned healthy next = assigned healthy roots := by
      unfold assigned
      change totalWeight roots = totalWeight next at total
      change totalEligible healthy roots = totalEligible healthy next at eligible
      rw [← total, ← eligible]
    change stored (postAll healthy next credits) =
      stored roots + (assigned healthy roots amount + assignedTotal healthy roots credits)
    rw [ih, (allocate_budget healthy roots amount).1]
    simp only [assignedTotal, equal, Nat.add_assoc]

/-- Pair corresponding calls in order, preserving the calls' separate floors. -/
theorem postAll_growth (healthy : Nat → Bool) (h : RootGrowth a b)
    (calls : List (Nat × Nat)) (order : ∀ p ∈ calls, p.1 ≤ p.2) :
    RootGrowth (postAll healthy a (calls.map Prod.fst)) (postAll healthy b (calls.map Prod.snd)) := by
  induction calls generalizing a b with
  | nil => exact h
  | cons p tail ih =>
    exact ih (allocate_growth h healthy (order p (by simp))) (fun q mem => order q (by simp [mem]))

def outstanding (roots : Roots) (position booked : Nat) := booked + preview roots position

/-- Allow either a balance observation or a successful full claim. An
    already-paid prefix is a ghost amount for the same provider. -/
def creditBalance (roots : Roots) (position booked alreadyPaid : Nat) (claim : Bool) : Nat × Nat :=
  let amount := outstanding roots position booked
  if claim then (0, alreadyPaid + amount) else (amount, alreadyPaid)

theorem creditBalance_total (roots : Roots) (position booked paid : Nat) (claim : Bool) :
    (creditBalance roots position booked paid claim).1 + (creditBalance roots position booked paid claim).2 =
      paid + outstanding roots position booked := by
  cases claim <;> simp [creditBalance, Nat.add_comm]

/-- At the same initial state, a componentwise larger sequence increases
    outstanding plus paid by at most the difference in assigned budgets. -/
theorem provider_comparison (healthy : Nat → Bool) (roots : Roots) (position booked paid : Nat)
    (calls : List (Nat × Nat)) (order : ∀ p ∈ calls, p.1 ≤ p.2) (claimLeft claimRight : Bool) :
    let left := creditBalance (postAll healthy roots (calls.map Prod.fst)) position booked paid claimLeft
    let right := creditBalance (postAll healthy roots (calls.map Prod.snd)) position booked paid claimRight
    left.1 + left.2 ≤ right.1 + right.2 ∧
    right.1 + right.2 + assignedTotal healthy roots (calls.map Prod.fst) ≤
      left.1 + left.2 + assignedTotal healthy roots (calls.map Prod.snd) := by
  dsimp
  simp only [creditBalance_total, outstanding]
  have bounds := preview_bounds (postAll_growth healthy (roots_refl roots) calls order) position
  rw [postAll_budget, postAll_budget] at bounds
  omega

open Inv59.Payout in
/-- Bind the numerical balance to the successful delivery projection. The
    payout snapshot is after the index's root-first touch. -/
theorem payout_of_preview (fund assign send : Inv59.Payout.Deliver) (c : Inv59.Payout.Custody)
    (s : Inv59.Payout.State) (ledger owner recipient position : Nat) (roots : Roots)
    (selected : s.positionOf (ledger, owner) = position)
    (absent : position = 0 → preview roots position = 0)
    (touched : position ≠ 0 → s.leafFees (selectedLeaf ledger position s) = preview roots position)
    (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (fits : outstanding roots position (s.owners (ledger, owner)) < 2^256) :
    claimEarnings fund assign send c ledger owner recipient s =
      sendCollateral fund assign send c ledger recipient
        (outstanding roots position (s.owners (ledger, owner))) (clearedEntitlement ledger owner s) := by
  apply claim_after_materialization _ _ _ _ _ _ _ _ _ eligible
  by_cases zero : position = 0
  · have noFees : preview roots 0 = 0 := zero ▸ absent zero
    simp only [materializedAmount, selected, zero, ite_true, outstanding, noFees, Nat.add_zero]
  · unfold outstanding at fits
    simp only [materializedAmount, selected, zero, ite_false, checkedAdd, touched zero,
      outstanding, fits, ite_true]


/-- Replace one credit at the same slot after a common prefix. This also applies
    to replacing a purchase release by a holding collection in matched
    counterfactuals whose other calls and checkpoint phases agree. -/
theorem replace_credit (healthy : Nat → Bool) (roots : Roots) (key : Nat)
    (prefixCalls suffixCalls : List Nat) (x y : Nat) (order : x ≤ y) :
    let before := postAll healthy roots prefixCalls
    let small := postAll healthy before (x :: suffixCalls)
    let large := postAll healthy before (y :: suffixCalls)
    preview small key ≤ preview large key ∧
    preview large key + assigned healthy before x ≤ preview small key + assigned healthy before y ∧
    preview large key + x ≤ preview small key + y := by
  dsimp
  let calls := (x, y) :: suffixCalls.map (fun amount => (amount, amount))
  have ordered : ∀ p ∈ calls, p.1 ≤ p.2 := by
    intro p mem
    simp only [calls, List.mem_cons, List.mem_map] at mem
    rcases mem with rfl | ⟨amount, _, rfl⟩
    · exact order
    · exact Nat.le_refl amount
  have limits := provider_comparison healthy (postAll healthy roots prefixCalls) key 0 0 calls
    ordered false false
  simp [calls, Function.comp_def, creditBalance, outstanding, assignedTotal] at limits
  have raw := (part_growth x y _ _ order (totalEligible_le healthy
    (postAll healthy roots prefixCalls))).2
  change assigned healthy (postAll healthy roots prefixCalls) y ≤
    assigned healthy (postAll healthy roots prefixCalls) x + (y - x) at raw
  omega

/-- Equality of the actual initial allocation floors suffices for equality
    of the full post-state, including all pending tags. -/
theorem replace_credit_eq (healthy : Nat → Bool) (roots : Roots) (suffixCalls : List Nat)
    (x y : Nat) (same : assigned healthy roots x = assigned healthy roots y) :
    postAll healthy roots (x :: suffixCalls) = postAll healthy roots (y :: suffixCalls) := by
  change postAll healthy (allocate healthy roots x) suffixCalls =
    postAll healthy (allocate healthy roots y) suffixCalls
  simp only [allocate, same]

/-- Compare the two observed sources at a matched allocation slot. The
    holding-side bound is in scaled cash before its last floor. -/
theorem purchase_le_holding_at_slot (healthy : Nat → Bool) (roots : Roots) (key : Nat)
    (prefixCalls suffixCalls : List Nat) (s : Inv08.Current.State) (history : List Deposit)
    (released t : Nat) (h : Represents s history released) (forward : s.through ≤ t)
    (book : BookCash) (holdingWeight common : Nat) (empty : book.escrow = 0)
    (covers : (vested s history t - released) * scale ≤ book.scaledCharge holdingWeight + book.carry) :
    let before := postAll healthy roots prefixCalls
    let purchase := (checkpoint s t).2
    let holding := ((book.accrue holdingWeight).collect).2
    let small := postAll healthy before ((purchase + common) :: suffixCalls)
    let large := postAll healthy before ((holding + common) :: suffixCalls)
    preview small key ≤ preview large key ∧ preview large key + purchase ≤ preview small key + holding := by
  dsimp
  have release := release_exact h forward
  have eq : (checkpoint s t).2 = vested s history t - released := by omega
  have order := (release_le_holding_iff book holdingWeight _ empty).2 (eq.symm ▸ covers)
  have limits := replace_credit healthy roots key prefixCalls suffixCalls _ _
    (Nat.add_le_add_right order common)
  exact ⟨limits.1, by have := limits.2.2; omega⟩

open Inv59.Payout in
/-- Count only the final provider delivery as paid. The other transfers
    in the trace fund the ledger and preserve the size of the entitlement. -/
theorem payout_delivery (fund assign send : Deliver) (c : Custody) (s : Inv59.Payout.State)
    (ledger owner recipient position : Nat) (roots : Roots) (funded : Inv59.Payout.State)
    (incoming : List Payment)
    (selected : s.positionOf (ledger, owner) = position)
    (absent : position = 0 → preview roots position = 0)
    (touched : position ≠ 0 → s.leafFees (selectedLeaf ledger position s) = preview roots position)
    (eligible : ¬ (recipient = 0 ∨ recipient = ledger))
    (fits : outstanding roots position (s.owners (ledger, owner)) < 2^256)
    (positive : outstanding roots position (s.owners (ledger, owner)) ≠ 0)
    (funding : fundLedger fund assign c ledger (clearedEntitlement ledger owner s) =
      some (funded, incoming))
    (accepted : send ⟨ledger, recipient, outstanding roots position (s.owners (ledger, owner))⟩ =
      some ()) :
    claimEarnings fund assign send c ledger owner recipient s =
      some (funded, incoming ++ [⟨ledger, recipient,
        outstanding roots position (s.owners (ledger, owner))⟩]) := by
  rw [payout_of_preview fund assign send c s ledger owner recipient position roots
    selected absent touched eligible fits]
  simp [sendCollateral, positive, funding, record, accepted]

end Inv50.Distribution

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for name in #[``Inv50.Distribution.holding_converts,
    ``Inv50.Distribution.release_le_holding_iff, ``Inv50.Distribution.release_exact,
    ``Inv50.Distribution.purchase_marginal, ``Inv50.Distribution.allocate_budget,
    ``Inv50.Distribution.previewed_budget, ``Inv50.Distribution.allocate_preview_assigned,
    ``Inv50.Distribution.allocate_preview, ``Inv50.Distribution.postAll_budget,
    ``Inv50.Distribution.provider_comparison, ``Inv50.Distribution.replace_credit,
    ``Inv50.Distribution.replace_credit_eq, ``Inv50.Distribution.purchase_le_holding_at_slot,
    ``Inv50.Distribution.payout_of_preview,
    ``Inv50.Distribution.payout_delivery] do
    let axioms ← Lean.collectAxioms name
    unless axioms.all allowed.contains do
      throwError "{name} uses unexpected axioms: {axioms}"
    logInfo m!"Audited {name}"
