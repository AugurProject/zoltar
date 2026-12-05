import Lean
import PinnedProjection

namespace OneResolutionFee


def ceilDiv (n d : Nat) : Nat := n / d + if n % d = 0 then 0 else 1

def requested (principal annualBps period : Nat) : Nat :=
  ceilDiv (principal * (annualBps * period)) yearBps

def floorCash (supply minimumRate : Nat) : Nat :=
  ceilDiv (supply * minimumRate) exchangeRateScale

def budget (questionUnits reservedCash net totalUnits : Nat) : Nat :=
  if net = 0 || totalUnits = 0 then 0
  else if reservedCash > questionUnits * net / (totalUnits * scale) then 0
  else questionUnits - ceilDiv (reservedCash * (totalUnits * scale)) net

theorem first_positive_request (q b : Nat) (positive : 0 < q) :
    charge false true q b = (true, min q b) := by
  simp [charge, Nat.ne_of_gt positive]

theorem zero_request (paid funded : Bool) (b : Nat) :
    charge paid funded 0 b = (paid, 0) := by simp [charge]

inductive Event where
  | reportingSchedule (funded : Bool) (request available : Nat)
  | forkSchedule
  | inherit
  | preserve

def step (paid : Bool) : Event → Bool × Nat
  | .reportingSchedule f q b => charge paid f q b
  | .forkSchedule => charge paid false 0 0
  | .inherit | .preserve => (paid, 0)

def replay (paid : Bool) : List Event → Bool × Nat
  | [] => (paid, 0)
  | e :: tail =>
    let (next, burned) := step paid e
    let (final, rest) := replay next tail
    (final, burned + rest)

theorem paid_step (e : Event) : step true e = (true, 0) := by
  cases e <;> simp [step, charge]

theorem paid_lineage (events : List Event) : replay true events = (true, 0) := by
  induction events with
  | nil => rfl
  | cons e tail ih => simp [replay, paid_step, ih]

theorem first_then_lineage (q b : Nat) (events : List Event)
    (positive : 0 < q) :
    replay false (.reportingSchedule true q b :: events) =
      (true, min q b) := by
  simp [replay, step, first_positive_request q b positive, paid_lineage]

theorem runoff (paid : Bool) (q b : Nat) :
    charge paid false q b = (paid, 0) := by simp [charge]

/-- Every skipped reporting schedule, child edge and fixed fork schedule before
    refunding preserves eligibility for the first positive funded schedule. -/
def skipsCharge : Event → Prop
  | .reportingSchedule funded q _ => funded = false ∨ q = 0
  | _ => True

theorem first_funded_after_skips (prior tail : List Event) (q b : Nat)
    (skipped : ∀ e ∈ prior, skipsCharge e) (positive : 0 < q) :
    replay false (prior ++ .reportingSchedule true q b :: tail) = (true, min q b) := by
  induction prior with
  | nil => exact first_then_lineage q b tail positive
  | cons e rest ih =>
    have h := skipped e (by simp)
    have unchanged : step false e = (false, 0) := by
      cases e with
      | reportingSchedule f r a =>
        change f = false ∨ r = 0 at h
        rcases h with rfl | rfl <;> simp [step, runoff, zero_request]
      | forkSchedule => rfl
      | inherit => rfl
      | preserve => rfl
    simp [replay, unchanged, ih (fun x hx => skipped x (by simp [hx]))]

theorem charge_bounded (paid funded : Bool) (q b : Nat) :
    (charge paid funded q b).2 ≤ q ∧ (charge paid funded q b).2 ≤ b := by
  unfold charge
  split
  · simp [Nat.min_le_left, Nat.min_le_right]
  · simp

theorem ceil_lower (n d : Nat) (hd : 0 < d) : n ≤ ceilDiv n d * d := by
  have splitN := Nat.div_add_mod n d
  have rem := Nat.mod_lt n hd
  unfold ceilDiv
  split
  · simp_all [Nat.mul_comm]
  · rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm (n / d)]
    omega

theorem ceil_le_iff (n d k : Nat) (hd : 0 < d) :
    ceilDiv n d ≤ k ↔ n ≤ k * d := by
  constructor
  · intro h
    exact Nat.le_trans (ceil_lower n d hd) (Nat.mul_le_mul_right d h)
  · intro h
    unfold ceilDiv
    have splitN := Nat.div_add_mod n d
    rw [Nat.mul_comm d] at splitN
    have quotient : n / d ≤ k := (Nat.div_le_iff_le_mul hd).mpr (by omega)
    split
    · simpa using quotient
    · rename_i rem
      have neq : n / d ≠ k := by
        intro eq
        rw [eq] at splitN
        omega
      omega

theorem request_rounding (principal annualBps period units : Nat) :
    requested principal annualBps period ≤ units ↔
      principal * (annualBps * period) ≤ units * yearBps :=
  ceil_le_iff _ _ _ (by decide)

theorem requested_zero_iff (principal annualBps period : Nat)
    (periodBound : minimumResolutionPeriod ≤ period) :
    requested principal annualBps period = 0 ↔ principal = 0 ∨ annualBps = 0 := by
  have minPositive : 0 < minimumResolutionPeriod := by decide
  have periodNonzero : period ≠ 0 := by omega
  rw [← Nat.le_zero, request_rounding]
  simp [Nat.mul_eq_zero, periodNonzero]

theorem zero_rate_request (principal period : Nat) :
    requested principal 0 period = 0 := by
  simp [requested, ceilDiv]

-- Fork continuation uses the source game of the same question. Its native
-- installation time is later than that game's, even when its local clock differs.
inductive GameOrigin (endDate : Nat) : Nat → Prop where
  | ordinary (installedAt : Nat) : endDate ≤ installedAt → GameOrigin endDate installedAt
  | carried {sourceAt childAt : Nat} :
      GameOrigin endDate sourceAt → sourceAt ≤ childAt → GameOrigin endDate childAt

theorem post_reporting_mint_closed {endDate installedAt : Nat}
    (game : GameOrigin endDate installedAt) (mintAt : Nat)
    (later : installedAt ≤ mintAt) :
    ¬ mintAt < endDate := by
  induction game with
  | ordinary _ ended => omega
  | carried _ chronological ih => exact ih (Nat.le_trans chronological later)

def remainingPrincipal (principal supply burned : Nat) : Nat :=
  ceilDiv (principal * (supply - burned)) supply

theorem redemption_principal_nonincreasing (principal supply burned : Nat)
    (positive : 0 < burned) (within : burned ≤ supply) :
    remainingPrincipal principal supply burned ≤ principal := by
  have supplyPositive : 0 < supply := by omega
  exact (ceil_le_iff _ _ _ supplyPositive).2
    (Nat.mul_le_mul_left _ (Nat.sub_le _ _))

-- Successful events on one question path after its ordinary game's end guard.
-- The event list consumed by the charge theorem retains only fee effects.
inductive PostEndTrace (annualBps period : Nat) : Nat → List Event → Prop where
  | done (principal : Nat) : PostEndTrace annualBps period principal []
  | report (principal available : Nat) (funded : Bool) {tail : List Event} :
      PostEndTrace annualBps period principal tail →
      PostEndTrace annualBps period principal
        (.reportingSchedule funded (requested principal annualBps period) available :: tail)
  | redeem (principal supply burned : Nat) (positive : 0 < burned) (within : burned ≤ supply)
      {tail : List Event} :
      PostEndTrace annualBps period (remainingPrincipal principal supply burned) tail →
      PostEndTrace annualBps period principal (.preserve :: tail)
  | inherit (principal : Nat) {tail : List Event} :
      PostEndTrace annualBps period principal tail →
      PostEndTrace annualBps period principal (.inherit :: tail)
  | fixedSchedule (principal : Nat) {tail : List Event} :
      PostEndTrace annualBps period principal tail →
      PostEndTrace annualBps period principal (.forkSchedule :: tail)
  | preserve (principal : Nat) {tail : List Event} :
      PostEndTrace annualBps period principal tail →
      PostEndTrace annualBps period principal (.preserve :: tail)

theorem zero_rate_lineage {principal period : Nat} {events : List Event}
    (trace : PostEndTrace 0 period principal events) (paid : Bool) :
    replay paid events = (paid, 0) := by
  induction trace with
  | done => rfl
  | report p available funded _ ih =>
    simp [replay, step, zero_rate_request, zero_request, ih]
  | redeem _ _ _ _ _ _ ih => simp [replay, step, ih]
  | inherit _ _ ih => simp [replay, step, ih]
  | fixedSchedule _ _ ih => simp [replay, step, zero_request, ih]
  | preserve _ _ ih => simp [replay, step, ih]

theorem zero_principal_lineage {principal annualBps period : Nat} {events : List Event}
    (trace : PostEndTrace annualBps period principal events) (paid : Bool)
    (zero : principal = 0) :
    replay paid events = (paid, 0) := by
  induction trace with
  | done => rfl
  | report p available funded _ ih =>
    simp [replay, step, zero, requested, ceilDiv, zero_request, ih zero]
  | redeem p supply burned positive within _ ih =>
    have nextZero : remainingPrincipal p supply burned = 0 :=
      Nat.le_zero.mp (zero ▸ redemption_principal_nonincreasing p supply burned positive within)
    simp [replay, step, ih nextZero]
  | inherit _ _ ih => simp [replay, step, ih zero]
  | fixedSchedule _ _ ih => simp [replay, step, zero_request, ih zero]
  | preserve _ _ ih => simp [replay, step, ih zero]

theorem first_zero_request_lineage {principal annualBps period : Nat} {events : List Event}
    (trace : PostEndTrace annualBps period principal events)
    (periodBound : minimumResolutionPeriod ≤ period)
    (zero : requested principal annualBps period = 0)
    (paid funded : Bool) (available : Nat) :
    replay paid (.reportingSchedule funded (requested principal annualBps period) available :: events)
      = (paid, 0) := by
  rw [replay, step, zero, zero_request]
  rcases (requested_zero_iff principal annualBps period periodBound).mp zero with hp | hr
  · simp [zero_principal_lineage trace paid hp]
  · subst annualBps
    simp [zero_rate_lineage trace paid]

theorem first_zero_cap_lineage (request : Nat) (events : List Event)
    (positive : 0 < request) :
    replay false (.reportingSchedule true request 0 :: events) = (true, 0) := by
  rw [first_then_lineage request 0 events positive]
  simp

theorem backing_rounding (supply minimumRate raw : Nat) :
    floorCash supply minimumRate ≤ raw ↔ supply * minimumRate ≤ raw * exchangeRateScale :=
  ceil_le_iff _ _ _ (by decide)

theorem cap_retains_floor_at_index (q reserved net total burned : Nat)
    (hn : 0 < net) (ht : 0 < total)
    (initial : reserved ≤ q * net / (total * scale))
    (cap : burned ≤ budget q reserved net total) :
    reserved ≤ (q - burned) * net / (total * scale) := by
  have hd : 0 < total * scale := Nat.mul_pos ht (by decide)
  have old := (Nat.le_div_iff_mul_le hd).mp initial
  have fits := (ceil_le_iff _ _ q hn).mpr (by simpa [Nat.mul_comm] using old)
  have hguard : ¬ q * net / (total * scale) < reserved := Nat.not_lt_of_ge initial
  simp [budget, Nat.ne_of_gt hn, Nat.ne_of_gt ht, hguard] at cap
  have left : ceilDiv (reserved * (total * scale)) net ≤ q - burned := by omega
  exact (Nat.le_div_iff_mul_le hd).mpr ((ceil_le_iff _ _ _ hn).mp left)

theorem positive_floor_leaves_weight (q reserved net total burned : Nat)
    (hr : 0 < reserved) (hn : 0 < net) (ht : 0 < total) (qLe : q ≤ total)
    (initial : reserved ≤ q * net / (total * scale))
    (cap : burned ≤ budget q reserved net total) : burned < total := by
  have kept := cap_retains_floor_at_index q reserved net total burned hn ht initial cap
  by_cases h : q ≤ burned
  · simp [Nat.sub_eq_zero_of_le h] at kept
    omega
  · omega

def scaledFee (burned net total : Nat) : Nat :=
  if burned = 0 || total = 0 then 0 else burned * net / total

def cashFee (burned net total carry : Nat) : Nat × Nat :=
  let earned := scaledFee burned net total + carry
  (earned / scale, earned % scale)

theorem cash_and_carry (burned net total carry : Nat) :
    (cashFee burned net total carry).1 * scale + (cashFee burned net total carry).2 =
      scaledFee burned net total + carry ∧
    (cashFee burned net total carry).2 < scale := by
  unfold cashFee
  exact ⟨by rw [Nat.mul_comm]; exact Nat.div_add_mod _ _, Nat.mod_lt _ (by decide)⟩

/-- Each fee conversion reads the previous book remainder and returns whole
    raw units for escrow. The remainder carries into the next conversion. -/
theorem successive_conversions (a n u b m v carry : Nat) :
    let first := cashFee a n u carry
    let second := cashFee b m v first.2
    (first.1 + second.1) * scale + second.2 =
      scaledFee a n u + scaledFee b m v + carry := by
  dsimp only
  rw [Nat.add_mul]
  have first := (cash_and_carry a n u carry).1
  have second := (cash_and_carry b m v (cashFee a n u carry).2).1
  omega

theorem no_cash_without_weight (net total carry : Nat) (hc : carry < scale) :
    cashFee 0 net total carry = (0, carry) := by
  simp [cashFee, scaledFee, Nat.div_eq_of_lt hc, Nat.mod_eq_of_lt hc]

theorem net_debit (cash carry earned : Nat) (hc : carry ≤ cash * scale)
    (he : earned ≤ cash * scale - carry) :
    (cash - (earned + carry) / scale) * scale - (earned + carry) % scale =
      cash * scale - carry - earned := by
  have paid : (earned + carry) / scale ≤ cash := by
    apply (Nat.div_le_iff_le_mul (by decide : 0 < scale)).mpr
    have hs : 0 < scale := by decide
    omega
  have splitN := Nat.div_add_mod (earned + carry) scale
  rw [Nat.sub_mul, Nat.mul_comm scale ((earned + carry) / scale)]
    at *
  omega

theorem index_nondecreasing (burned net total : Nat) (ht : 0 < total)
    (hb : burned ≤ total) :
    (total - burned) * net ≤ total * (net - scaledFee burned net total) := by
  have earnedLe : scaledFee burned net total ≤ net := by
    unfold scaledFee
    split
    · omega
    · apply (Nat.div_le_iff_le_mul ht).mpr
      have h := Nat.mul_le_mul_right net hb
      rw [Nat.mul_comm net total]
      omega
  have cost : total * scaledFee burned net total ≤ burned * net := by
    unfold scaledFee
    split
    · simp
    · exact Nat.mul_div_le _ _
  rw [Nat.sub_mul, Nat.mul_sub]
  omega

theorem floor_at_improved_index
    (remaining reserved net total nextNet nextTotal : Nat)
    (ht : 0 < total) (hn : 0 < nextTotal)
    (old : reserved ≤ remaining * net / (total * scale))
    (index : nextTotal * net ≤ total * nextNet) :
    reserved ≤ remaining * nextNet / (nextTotal * scale) := by
  have hs : 0 < scale := by decide
  have oldCross := (Nat.le_div_iff_mul_le (Nat.mul_pos ht hs)).mp old
  apply (Nat.le_div_iff_mul_le (Nat.mul_pos hn hs)).mpr
  apply Nat.le_of_mul_le_mul_left _ ht
  calc
    _ = nextTotal * (reserved * (total * scale)) := by ac_rfl
    _ ≤ nextTotal * (remaining * net) := Nat.mul_le_mul_left _ oldCross
    _ = remaining * (nextTotal * net) := by ac_rfl
    _ ≤ remaining * (total * nextNet) := Nat.mul_le_mul_left _ index
    _ = _ := by ac_rfl

theorem charge_retains_floor (q reserved net total burned : Nat)
    (hn : 0 < net) (ht : burned < total)
    (initial : reserved ≤ q * net / (total * scale))
    (cap : burned ≤ budget q reserved net total) :
    reserved ≤ (q - burned) * (net - scaledFee burned net total) /
      ((total - burned) * scale) :=
  floor_at_improved_index _ _ _ _ _ _ (by omega) (by omega)
    (cap_retains_floor_at_index _ _ _ _ _ hn (by omega) initial cap)
    (index_nondecreasing _ _ _ (by omega) (by omega))

def streamEnd (rate endLimit requestedEnd clock granularity available : Nat) : Nat :=
  let last := min (min requestedEnd endLimit) (clock + available / rate)
  let rounded := last - last % granularity
  if rate = 0 || rounded ≤ clock then clock else rounded

theorem holding_spend (rate limit stop clock bucket b reserve elapsed : Nat)
    (time : elapsed ≤ streamEnd rate limit stop clock bucket (b - reserve) - clock) :
    elapsed * rate ≤ b - reserve := by
  simp only [streamEnd] at time
  split at time
  · simp at time
    simp [time]
  · have endLe : min (min stop limit) (clock + (b - reserve) / rate) ≤
        clock + (b - reserve) / rate := Nat.min_le_right ..
    let last := min (min stop limit) (clock + (b - reserve) / rate)
    have roundedLe : last - last % bucket ≤ clock + (b - reserve) / rate :=
      Nat.le_trans (Nat.sub_le last _) endLe
    have duration := Nat.le_trans time (Nat.sub_le_sub_right roundedLe clock)
    rw [Nat.add_sub_cancel_left] at duration
    exact Nat.le_trans (Nat.mul_le_mul_right rate duration)
      (by rw [Nat.mul_comm]; exact Nat.mul_div_le _ _)

theorem holding_preserves_reserved_units (rate limit stop clock bucket b reserve elapsed : Nat)
    (time : elapsed ≤ streamEnd rate limit stop clock bucket (b - reserve) - clock) :
    min b reserve ≤ b - elapsed * rate := by
  have := holding_spend rate limit stop clock bucket b reserve elapsed time
  omega

-- After an aggregate holding debit, the latched reserve still fits at the new
-- index if the same floor, principal and supply apply. Other streams may
-- contribute to aggregateBurned and hence to the change in the common index.
theorem holding_preserves_budget
    (q reserved net total aggregateBurned rate limit stop clock bucket reserve elapsed : Nat)
    (hn : 0 < net) (ht : aggregateBurned < total)
    (initial : reserved ≤ q * net / (total * scale))
    (time : elapsed ≤
      streamEnd rate limit stop clock bucket (budget q reserved net total - reserve) - clock) :
    min (budget q reserved net total) reserve ≤
      budget (q - elapsed * rate) reserved (net - scaledFee aggregateBurned net total)
        (total - aggregateBurned) := by
  let keep := min (budget q reserved net total) reserve
  have cap : elapsed * rate + keep ≤ budget q reserved net total := by
    have spend := holding_spend _ _ _ _ _ _ _ _ time
    omega
  have ht0 : 0 < total := by omega
  have ht1 : 0 < total - aggregateBurned := by omega
  have index := index_nondecreasing aggregateBurned net total ht0 (by omega)
  have hn1 : 0 < net - scaledFee aggregateBurned net total := by
    by_cases h : net - scaledFee aggregateBurned net total = 0
    · rw [h, Nat.mul_zero] at index
      have := Nat.mul_pos ht1 hn
      omega
    · omega
  have atNew := floor_at_improved_index _ _ _ _ _ _ ht0 ht1
    (cap_retains_floor_at_index _ _ _ _ _ hn ht0 initial cap) index
  have capQ : budget q reserved net total ≤ q := by
    unfold budget
    split
    · simp
    · split
      · simp
      · exact Nat.sub_le _ _
  have left : keep ≤ q - elapsed * rate := by omega
  rw [← Nat.sub_sub] at atNew
  have denominator : 0 < (total - aggregateBurned) * scale := Nat.mul_pos ht1 (by decide)
  have floorFits := (Nat.le_div_iff_mul_le denominator).mp atNew
  have ceilFits := (ceil_le_iff _ _ _ hn1).mpr floorFits
  have guard : reserved ≤ (q - elapsed * rate) * (net - scaledFee aggregateBurned net total) /
      ((total - aggregateBurned) * scale) := by
    apply (Nat.le_div_iff_mul_le denominator).mpr
    exact Nat.le_trans floorFits (Nat.mul_le_mul_right _ (Nat.sub_le _ _))
  have noShort := Nat.not_lt_of_ge guard
  have remaining : keep ≤ q - elapsed * rate -
      ceilDiv (reserved * ((total - aggregateBurned) * scale))
        (net - scaledFee aggregateBurned net total) := by omega
  change keep ≤ budget (q - elapsed * rate) reserved
    (net - scaledFee aggregateBurned net total) (total - aggregateBurned)
  have nextBudget : budget (q - elapsed * rate) reserved
      (net - scaledFee aggregateBurned net total) (total - aggregateBurned) =
      q - elapsed * rate - ceilDiv (reserved * ((total - aggregateBurned) * scale))
        (net - scaledFee aggregateBurned net total) := by
    simp [budget, Nat.ne_of_gt hn1, Nat.ne_of_gt ht1, noShort]
  rw [nextBudget]
  exact remaining

def vested (amount start duration time : Nat) : Nat :=
  amount * (min time (start + duration) - start) / duration

theorem stream_integral (amount start duration time : Nat) :
    amount * min time (start + duration) - amount * start =
      amount * (min time (start + duration) - start) := by
  rw [Nat.mul_sub]

theorem unvested_at_funding (amount start duration : Nat) :
    vested amount start duration start = 0 := by
  simp [vested, Nat.min_eq_left (Nat.le_add_right ..)]

theorem vests_at_duration (amount start duration time : Nat) (hd : 0 < duration)
    (after : start + duration ≤ time) : vested amount start duration time = amount := by
  simp [vested, Nat.min_eq_right after, Nat.mul_div_cancel _ hd]

theorem checkpoint_telescopes (integral released duration : Nat)
    (le : released * duration ≤ integral) (hd : 0 < duration) :
    released + (integral - released * duration) / duration = integral / duration := by
  have h : integral - released * duration + released * duration = integral := by omega
  calc
    _ = (integral - released * duration + released * duration) / duration := by
      rw [Nat.mul_comm released duration, Nat.add_mul_div_left _ _ hd, Nat.add_comm]
    _ = _ := by rw [h]

-- The cumulative expiry integral partitions stream numerators at a wall-clock time.
theorem expiry_partition (streams : List (Nat × Nat)) (time : Nat) :
    (streams.map (fun (amount, expiry) => amount * min time expiry)).sum =
      (streams.map (fun (amount, expiry) => if expiry ≤ time then 0 else amount)).sum * time +
      (streams.map (fun (amount, expiry) => if expiry ≤ time then amount * expiry else 0)).sum := by
  induction streams with
  | nil => simp
  | cons s tail ih =>
    obtain ⟨amount, expiry⟩ := s
    by_cases h : expiry ≤ time
    · simp [ih, h, Nat.min_eq_right h]
      omega
    · simp [ih, h, Nat.min_eq_left (by omega : time ≤ expiry), Nat.add_mul]
      omega

-- The charge projection alone permits a positive request after zero. The
-- source constraints on the post-end trace are essential to exclude it.
example : replay false [.reportingSchedule true 0 1, .reportingSchedule true 1 1] =
    (true, 1) := by decide
-- Positive request while funded with a zero cap consumes the latch without a debit.
example : charge false true 1 0 = (true, 0) := by decide
example : charge false false 1 1 = (false, 0) := by decide
-- A debit may also convert to zero raw cash while adding to fee carry.
example : cashFee 1 scale scale 0 = (0, 1) := by decide

-- Two raw collateral units, a 50% minimum backing rate and a three-day
-- period at one basis point. The fee has weight but funds no raw stream.
example :
    let principal := 2 * scale
    let q := requested principal 1 (3 * 86400)
    let b := budget principal (floorCash 2 (exchangeRateScale / 2)) principal principal
    charge false true q b = (true, 1644) ∧ cashFee 1644 principal principal 0 = (0, 1644) :=
  by decide

-- Independent branches of an unpaid snapshot can each charge on their own
-- first reporting schedule. The inheritance step copies the actual bit.
example :
    replay false [.inherit, .reportingSchedule true 1 1] = (true, 1) ∧
    replay false [.inherit, .reportingSchedule true 2 2] = (true, 2) := by decide

/-- The first positive charge on a lineage contributes precisely its raw quotient to
    release at maturity, even in a stream book with an arbitrary other integral. -/
theorem first_charge_matures (q cap net total carry start duration time otherIntegral : Nat)
    (tail : List Event) (positive : 0 < q) (period : 0 < duration)
    (mature : start + duration ≤ time) :
    let debit := (charge false true q cap).2
    let cash := cashFee debit net total carry
    replay false (.reportingSchedule true q cap :: tail) = (true, min q cap) ∧
      cash.1 * scale + cash.2 = scaledFee (min q cap) net total + carry ∧
      cash.2 < scale ∧
      (otherIntegral + cash.1 * (min time (start + duration) - start)) / duration =
        otherIntegral / duration + cash.1 := by
  dsimp only
  rw [first_positive_request q cap positive]
  exact ⟨first_then_lineage q cap tail positive,
    (cash_and_carry _ _ _ _).1, (cash_and_carry _ _ _ _).2, by
      rw [Nat.min_eq_right mature, Nat.add_sub_cancel_left, Nat.add_mul_div_right _ _ period]⟩

end OneResolutionFee

#print axioms OneResolutionFee.first_then_lineage
#print axioms OneResolutionFee.request_rounding
#print axioms OneResolutionFee.backing_rounding
#print axioms OneResolutionFee.cash_and_carry
#print axioms OneResolutionFee.charge_retains_floor
#print axioms OneResolutionFee.net_debit
#print axioms OneResolutionFee.index_nondecreasing
#print axioms OneResolutionFee.holding_preserves_budget
#print axioms OneResolutionFee.vests_at_duration
#print axioms OneResolutionFee.checkpoint_telescopes
#print axioms OneResolutionFee.expiry_partition
#print axioms OneResolutionFee.requested_zero_iff
#print axioms OneResolutionFee.post_reporting_mint_closed
#print axioms OneResolutionFee.redemption_principal_nonincreasing
#print axioms OneResolutionFee.zero_rate_lineage
#print axioms OneResolutionFee.zero_principal_lineage
#print axioms OneResolutionFee.first_zero_request_lineage
#print axioms OneResolutionFee.first_zero_cap_lineage

#print axioms OneResolutionFee.successive_conversions

#print axioms OneResolutionFee.first_charge_matures

#print axioms OneResolutionFee.runoff
#print axioms OneResolutionFee.zero_request
#print axioms OneResolutionFee.first_funded_after_skips
