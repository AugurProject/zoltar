import Inv10

namespace Inv10.Comparison

def combined (receiver : Capital) (fill : Nat) (perLot : Capital) : Capital :=
  (move (lots fill perLot) receiver (lots fill perLot)).2

-- Keep both Solidity divisions in their original order.
theorem combined_healthy (receiver perLot : Capital) (fill multiplier price : Nat)
    (multiplierPositive : 0 < multiplier)
    (receiverLive : 0 < receiver.commitment)
    (lotLive : 0 < (lots fill perLot).commitment)
    (receiverHealthy : price ≤ maxPrice receiver multiplier)
    (lotHealthy : price ≤ maxPrice (lots fill perLot) multiplier) :
    price ≤ maxPrice (combined receiver fill perLot) multiplier := by
  let share := lots fill perLot
  change price ≤ maxPrice share multiplier at lotHealthy
  have addedLive : 0 < receiver.commitment + share.commitment := by omega
  have left := (Nat.le_div_iff_mul_le receiverLive).mp receiverHealthy
  have right := (Nat.le_div_iff_mul_le lotLive).mp lotHealthy
  have inner :
      receiver.rep * bps / multiplier + share.rep * bps / multiplier ≤
        (receiver.rep + share.rep) * bps / multiplier := by
    rw [Nat.add_mul, Nat.add_div multiplierPositive]
    split <;> omega
  change price ≤ ((receiver.rep + share.rep) * bps / multiplier) * pricePrecision /
    (receiver.commitment + share.commitment)
  apply (Nat.le_div_iff_mul_le addedLive).mpr
  rw [Nat.mul_add]
  have scaled := Nat.mul_le_mul_right pricePrecision inner
  rw [Nat.add_mul] at scaled
  exact Nat.le_trans (Nat.add_le_add left right) scaled

def emptyReport : Report := ⟨0, 0, fun _ => 0, 0⟩

def record (r : Report) (price time : Nat) : Report :=
  ⟨r.epoch + 1, price, fun e => if e = r.epoch + 1 then time else r.time e, r.restart⟩

-- During imports prices are cached without observing. At sealing, a valid
-- cached price is observed at activation time. Later reports stamp the healthy suffix.
inductive CohortHistory (threshold : Nat) : Report → Clock → Nat → Prop where
  | activateFresh (time cachedPrice validUntil : Nat) (valid : time < validUntil) :
      CohortHistory threshold (record emptyReport cachedPrice time)
        (observe (record emptyReport cachedPrice time) (initialClock emptyReport) threshold) time
  | activateExpired (time validUntil : Nat) (expired : validUntil ≤ time) :
      CohortHistory threshold emptyReport (initialClock emptyReport) time
  | accept {r c last} (history : CohortHistory threshold r c last)
      (price time : Nat) (ordered : last ≤ time) :
      CohortHistory threshold (record r price time) (observe (record r price time) c threshold) time

private theorem recorded_bounds (r : Report) (c : Clock) (threshold price time : Nat)
    (stamp : effective c ≤ r.epoch) (floor : c.floor = 0) :
    let next := record r price time
    let leaf := observe next c threshold
    effective leaf ≤ next.epoch ∧ leaf.floor = 0 ∧
      (threshold < next.price → effective leaf < next.epoch) := by
  by_cases healthy : price ≤ threshold
  · have mutationBound : c.mutation ≤ (record r price time).epoch := by
      unfold effective at stamp
      change c.mutation ≤ r.epoch + 1
      omega
    have stamped := healthy_observation_stamps (record r price time) c threshold healthy mutationBound
    dsimp only
    rw [stamped]
    simp [observe, record, healthy, recovered, floor, Nat.not_lt.mpr healthy]
  · have earlier : effective c < r.epoch + 1 := by omega
    simp [observe, record, healthy, floor, Nat.le_of_lt earlier, earlier]

theorem history_bounds {threshold r c last} (history : CohortHistory threshold r c last) :
    effective c ≤ r.epoch ∧ c.floor = 0 ∧
      (threshold < r.price → effective c < r.epoch) ∧
      ∀ e, e ≤ r.epoch → r.time e ≤ last := by
  induction history with
  | activateFresh time price _ _ =>
      obtain ⟨stamp, floor, distressed⟩ :=
        recorded_bounds emptyReport (initialClock emptyReport) threshold price time (by decide) rfl
      exact ⟨stamp, floor, distressed, fun e _ => by
        simp only [record, emptyReport]
        by_cases first : e = 0 + 1 <;> simp only [first, ↓reduceIte] <;> omega⟩
  | activateExpired => simp [emptyReport, initialClock, effective]
  | accept _ price time ordered previous =>
      obtain ⟨stamp, floor, distressed⟩ := recorded_bounds _ _ threshold price time previous.1 previous.2.1
      refine ⟨stamp, floor, distressed, fun e bounded => ?_⟩
      change e ≤ _ + 1 at bounded
      simp only [record]
      split
      · exact Nat.le_refl _
      · exact Nat.le_trans (previous.2.2.2 e (by omega)) ordered

theorem standalone_observation {threshold r cohort last}
    (history : CohortHistory threshold r cohort last) (unhealthy : threshold < r.price) :
    let observation := adverse r (splitClock cohort) threshold
    observation = effective cohort + 1 ∧ observation ≠ 0 ∧
      observation ≤ r.epoch ∧ r.time observation ≤ last := by
  have bounds := history_bounds history
  have before := bounds.2.2.1 unhealthy
  have stamp : effective (splitClock cohort) = effective cohort := rfl
  have different : effective cohort ≠ r.epoch := by omega
  have seen : effective cohort + 1 ≤ r.epoch := by omega
  simp [adverse, Nat.not_le.mpr unhealthy, stamp, different, seen, bounds.2.2.2 _ seen]

-- Use one bid's fill and evaluate both claim-time clocks on equal principal.
theorem same_bid_no_faster {r cohort last} (receiver : Clock) (capital perLot : Capital)
    (fill multiplier mergeTime now validUntil principal : Nat)
    (fillPositive : 0 < fill) (multiplierPositive : 0 < multiplier)
    (receiverLive : 0 < capital.commitment) (perLotLive : 0 < perLot.commitment)
    (aligned : multiplier ∣ perLot.rep * bps)
    (history : CohortHistory (maxPrice perLot multiplier) r cohort last)
    (throughClaim : last ≤ mergeTime)
    (receiverStamp : effective receiver = r.epoch)
    (receiverHealthy : r.price ≤ maxPrice capital multiplier)
    (freshBranch : maxPrice (combined capital fill perLot) multiplier < r.price) :
    let lotThreshold := maxPrice (lots fill perLot) multiplier
    let mergedThreshold := maxPrice (combined capital fill perLot) multiplier
    let standalone := claimClock r cohort none lotThreshold mergeTime validUntil
    let merged := claimClock r cohort (some receiver) mergedThreshold mergeTime validUntil
    let observation := adverse r standalone lotThreshold
    observation = effective cohort + 1 ∧ observation ≠ 0 ∧
      r.time observation ≤ mergeTime ∧ paid r standalone observation = 0 ∧
      adverse r merged mergedThreshold = r.epoch ∧ paid r merged r.epoch = 0 ∧
      elapsed r merged r.epoch now = now - mergeTime ∧
      vested principal 0 (elapsed r merged r.epoch now) ≤
        vested principal 0 (elapsed r standalone observation now) := by
  dsimp only [claimClock]
  have lotLive := Nat.mul_pos fillPositive perLotLive
  have lotAdverse : maxPrice (lots fill perLot) multiplier < r.price := by
    apply Nat.lt_of_not_ge
    intro healthy
    exact (Nat.not_le.mpr freshBranch)
      (combined_healthy capital perLot fill multiplier r.price multiplierPositive
        receiverLive lotLive receiverHealthy healthy)
  have lotThreshold := aligned_lot_price perLot fill multiplier fillPositive aligned
  have observation := standalone_observation history (by rwa [lotThreshold] at lotAdverse)
  rw [← lotThreshold] at observation
  have seen := Nat.le_trans observation.2.2.2 throughClaim
  have latestSeen := Nat.le_trans ((history_bounds history).2.2.2 _ (Nat.le_refl _)) throughClaim
  -- The global restart affects display only, so it can be zeroed for elapsed time.
  let elapsedReport := { r with restart := 0 }
  have epochPositive : 0 < r.epoch := by
    have lower := observation.1
    have upper := observation.2.2.1
    omega
  have fresh := newly_distressed elapsedReport receiver
    (maxPrice (combined capital fill perLot) multiplier) mergeTime validUntil
    receiverStamp epochPositive freshBranch latestSeen (Nat.zero_le _)
  obtain ⟨mergedObservation, _, mergedPaid, mergedElapsed⟩ := fresh
  refine ⟨observation.1, observation.2.1, seen, by simp [paid, splitClock]; exact ite_self 0,
    mergedObservation, mergedPaid, mergedElapsed now, ?_⟩
  rw [show elapsed r (mergeClock r receiver _ mergeTime validUntil) r.epoch now =
    now - mergeTime from mergedElapsed now]
  exact merge_no_faster_than_split r (splitClock cohort) _ mergeTime now principal
    seen (Nat.zero_le _) observation.2.1

-- A report at the lot threshold is healthy even with a nonzero rounding remainder.
example : let receiver : Capital := ⟨7, 5⟩
    let perLot : Capital := ⟨5, 6⟩
    maxPrice perLot 12500 ≤ maxPrice (combined receiver 1 perLot) 12500 := by
  exact combined_healthy _ _ _ _ _ (by decide) (by decide) (by decide) (by decide) (by decide)

-- Expiry equality skips the cached report. A healthy report at threshold
-- equality can then stamp the cohort, even if the relapse is in the same block.
example :
    let first := record emptyReport 8 10
    let relapse := record first 9 10
    let cohort := observe relapse (observe first (initialClock emptyReport) 8) 8
    adverse relapse (splitClock cohort) 8 = 2 := by
  dsimp only
  have reached := CohortHistory.activateExpired (threshold := 8) 10 10 (by decide)
  have history := (reached.accept 8 10 (by decide)).accept 9 10 (by decide)
  exact (standalone_observation history (by decide)).1

-- The receiver is exactly at its threshold. The adverse activation report is
-- inherited even though the latest report comes from a later accepted price.
example :
    let perLot : Capital := ⟨5, 5⟩
    let receiver : Capital := ⟨7, 5⟩
    let atActivation := record emptyReport pricePrecision 10
    let r := record atActivation pricePrecision 20
    let cohort := observe r (observe atActivation (initialClock emptyReport)
      (maxPrice perLot 12500)) (maxPrice perLot 12500)
    let standalone := claimClock r cohort none (maxPrice (lots 1 perLot) 12500) 30 100
    let merged := claimClock r cohort (some ⟨2, 0, 0, 0, 0⟩)
      (maxPrice (combined receiver 1 perLot) 12500) 30 100
    r.price = maxPrice receiver 12500 ∧
      adverse r standalone (maxPrice (lots 1 perLot) 12500) = 1 ∧
      vested 3600 0 (elapsed r merged 2 60) ≤ vested 3600 0 (elapsed r standalone 1 60) := by
  dsimp only
  have reached := CohortHistory.activateFresh (threshold := maxPrice ⟨5, 5⟩ 12500)
    10 pricePrecision 100 (by decide)
  have history := reached.accept pricePrecision 20 (by decide)
  have result := same_bid_no_faster ⟨2, 0, 0, 0, 0⟩ ⟨7, 5⟩ ⟨5, 5⟩
    1 12500 30 60 100 3600
    (by decide) (by decide) (by decide) (by decide) (by decide) history (by decide)
    (by decide) (by decide) (by decide)
  exact ⟨by decide, result.1, result.2.2.2.2.2.2.2⟩

#print axioms combined_healthy
#print axioms history_bounds
#print axioms standalone_observation
#print axioms same_bid_no_faster

end Inv10.Comparison
