import Inv10Source

namespace Inv10

structure Clock where
  observed : Nat
  mutation : Nat
  floor : Nat
  penaltyTime : Nat
  paid : Nat
  deriving DecidableEq

structure Report where
  epoch : Nat
  price : Nat
  time : Nat → Nat
  restart : Nat

def effective (c : Clock) := max c.observed c.mutation

-- Live leaf only. The other index guards return zero before consulting epochs.
def adverse (r : Report) (c : Clock) (threshold : Nat) :=
  if r.price ≤ threshold ∨ effective c = r.epoch then 0 else effective c + 1

def auctionStart (r : Report) (c : Clock) (observation : Nat) :=
  max (r.time observation) c.floor

def started (r : Report) (c : Clock) (observation : Nat) :=
  if observation = 0 then 0 else max (auctionStart r c observation) r.restart

def elapsed (r : Report) (c : Clock) (observation now : Nat) :=
  if observation = 0 then 0 else now - auctionStart r c observation

def paid (r : Report) (c : Clock) (observation : Nat) :=
  if c.penaltyTime = r.time observation then c.paid else 0

def splitClock (cohort : Clock) : Clock :=
  ⟨cohort.observed, cohort.mutation, 0, 0, 0⟩

def mergeClock (r : Report) (receiver : Clock) (threshold now validUntil : Nat) : Clock :=
  let e := effective receiver
  let next :=
    if e = r.epoch ∧ threshold < r.price then ⟨e - 1, e - 1, now, 0, 0⟩
    else { receiver with observed := e, mutation := e }
  if r.price ≤ threshold ∧ now < validUntil then { next with mutation := r.epoch }
  else next

def claimClock (r : Report) (cohort : Clock) (receiver : Option Clock)
    (threshold now validUntil : Nat) : Clock :=
  match receiver with
  | none => splitClock cohort
  | some c => mergeClock r c threshold now validUntil

def initialClock (r : Report) : Clock := ⟨0, r.epoch, 0, 0, 0⟩

def vested (principal paidBefore age : Nat) :=
  (principal + paidBefore) * min age auctionDuration / auctionDuration

def takeRewardBudget (principal paidBefore age : Nat) := vested principal paidBefore age - paidBefore

structure Capital where
  rep : Nat
  commitment : Nat

def lots (fill : Nat) (perLot : Capital) : Capital :=
  ⟨fill * perLot.rep, fill * perLot.commitment⟩

def move (cohort receiver share : Capital) : Capital × Capital :=
  (⟨cohort.rep - share.rep, cohort.commitment - share.commitment⟩,
   ⟨receiver.rep + share.rep, receiver.commitment + share.commitment⟩)

def maxPrice (position : Capital) (multiplier : Nat) :=
  (position.rep * bps / multiplier) * pricePrecision / position.commitment

theorem lot_accounting (remaining fill : Nat) (perLot receiver : Capital) :
    move (lots remaining perLot) receiver (lots fill perLot) =
      (lots (remaining - fill) perLot,
       ⟨receiver.rep + fill * perLot.rep, receiver.commitment + fill * perLot.commitment⟩) := by
  simp [lots, move, Nat.sub_mul]

theorem capital_conserved (cohort receiver share : Capital)
    (repFits : share.rep ≤ cohort.rep) (commitmentFits : share.commitment ≤ cohort.commitment) :
    let (left, right) := move cohort receiver share
    left.rep + right.rep = cohort.rep + receiver.rep ∧
    left.commitment + right.commitment = cohort.commitment + receiver.commitment := by
  dsimp [move]
  omega

theorem aligned_lot_price (perLot : Capital) (n multiplier : Nat)
    (positive : 0 < n) (aligned : multiplier ∣ perLot.rep * bps) :
    maxPrice (lots n perLot) multiplier = maxPrice perLot multiplier := by
  rcases aligned with ⟨q, hq⟩
  simp only [maxPrice, lots, Nat.mul_assoc, hq]
  by_cases zero : multiplier = 0
  · simp [zero]
  · have hm : 0 < multiplier := Nat.pos_of_ne_zero zero
    rw [← Nat.mul_assoc n multiplier q, Nat.mul_comm n multiplier, Nat.mul_assoc multiplier n q,
      Nat.mul_div_cancel_left _ hm, Nat.mul_div_cancel_left _ hm,
      Nat.mul_assoc, Nat.mul_div_mul_left _ _ positive]

theorem split_inherits (r : Report) (cohort : Clock) (threshold now : Nat)
    (noMergeFloor : cohort.floor = 0) :
    let obs := adverse r cohort threshold
    adverse r (splitClock cohort) threshold = obs ∧
    started r (splitClock cohort) obs = started r cohort obs ∧
    elapsed r (splitClock cohort) obs now = elapsed r cohort obs now := by
  simp [adverse, splitClock, effective, started, elapsed, auctionStart, noMergeFloor]
  rfl

theorem merge_independent (r : Report) (cohort another receiver : Clock)
    (threshold now validUntil : Nat) :
    claimClock r cohort (some receiver) threshold now validUntil =
      claimClock r another (some receiver) threshold now validUntil := rfl

theorem still_distressed (r : Report) (receiver : Clock) (before after now validUntil : Nat)
    (previously : before < r.price) (remains : after < r.price)
    (openEpoch : effective receiver ≠ r.epoch) :
    let obs := adverse r receiver before
    let next := mergeClock r receiver after now validUntil
    adverse r next after = obs ∧
    started r next obs = started r receiver obs ∧
    elapsed r next obs now = elapsed r receiver obs now ∧
    paid r next obs = paid r receiver obs := by
  simp only [mergeClock, openEpoch, false_and, ite_false, Nat.not_le.mpr remains]
  simp [adverse, Nat.not_le.mpr previously, Nat.not_le.mpr remains, effective, started, elapsed, auctionStart, paid]

theorem newly_distressed (r : Report) (receiver : Clock) (after now validUntil : Nat)
    (healthyEpoch : effective receiver = r.epoch) (nonzero : 0 < r.epoch)
    (unhealthy : after < r.price) (seen : r.time r.epoch ≤ now) (restart : r.restart ≤ now) :
    let next := mergeClock r receiver after now validUntil
    adverse r next after = r.epoch ∧ started r next r.epoch = now ∧
    paid r next r.epoch = 0 ∧
    ∀ t, elapsed r next r.epoch t = t - now := by
  have pred : r.epoch - 1 ≠ r.epoch := by omega
  have succ : r.epoch - 1 + 1 = r.epoch := by omega
  simp only [mergeClock, healthyEpoch, unhealthy, true_and, ite_true,
    Nat.not_le.mpr unhealthy, false_and, ite_false]
  simp [adverse, effective, Nat.not_le.mpr unhealthy, pred, succ, started, Nat.ne_of_gt nonzero,
    elapsed, auctionStart, Nat.max_eq_right seen, Nat.max_eq_left restart, paid]

theorem fresh_vesting (principal sinceMerge alternativeAge : Nat)
    (older : sinceMerge ≤ alternativeAge) :
    takeRewardBudget principal 0 0 = 0 ∧
    vested principal 0 sinceMerge ≤ vested principal 0 alternativeAge ∧
    vested principal 0 auctionDuration = principal := by
  have durationPositive : 0 < auctionDuration := by decide
  simp only [takeRewardBudget, vested, Nat.add_zero, Nat.sub_zero]
  have clamped : min sinceMerge auctionDuration ≤ min alternativeAge auctionDuration := by omega
  refine ⟨by simp, Nat.div_le_div_right (Nat.mul_le_mul_left _ clamped), ?_⟩
  rw [Nat.min_self, Nat.mul_div_cancel _ durationPositive]

theorem full_vesting_requires_hour (principal age : Nat)
    (positive : 0 < principal) (early : age < auctionDuration) :
    vested principal 0 age < principal := by
  have durationPositive : 0 < auctionDuration := by decide
  simp only [vested, Nat.add_zero, Nat.min_eq_left (Nat.le_of_lt early)]
  exact (Nat.div_lt_iff_lt_mul durationPositive).2 (Nat.mul_lt_mul_of_pos_left early positive)

theorem merge_no_faster_than_split (r : Report) (cohort : Clock)
    (observation mergeTime now principal : Nat)
    (seen : r.time observation ≤ mergeTime) (floorBound : cohort.floor ≤ mergeTime)
    (distressed : observation ≠ 0) :
    vested principal 0 (now - mergeTime) ≤ vested principal 0 (elapsed r cohort observation now) := by
  have older : now - mergeTime ≤ elapsed r cohort observation now := by
    simp only [elapsed, distressed, ite_false, auctionStart]
    exact Nat.sub_le_sub_left (Nat.max_le.mpr ⟨seen, floorBound⟩) now
  exact (fresh_vesting principal _ _ older).2.1

theorem healthy_merge_clears (r : Report) (receiver : Clock) (threshold now validUntil : Nat)
    (bounded : effective receiver ≤ r.epoch)
    (healthy : r.price ≤ threshold) (fresh : now < validUntil) :
    let next := mergeClock r receiver threshold now validUntil
    effective next = r.epoch ∧ adverse r next threshold = 0 ∧
    started r next (adverse r next threshold) = 0 ∧
    elapsed r next (adverse r next threshold) now = 0 := by
  simp only [mergeClock, Nat.not_lt.mpr healthy, and_false, ite_false, healthy, fresh,
    and_self, ite_true]
  simp [effective, adverse, healthy, started, elapsed]
  unfold effective at bounded
  omega

def recovered (c : Clock) (epoch : Nat) : Clock := { c with observed := epoch }

theorem next_adverse (previous current : Report) (c : Clock) (threshold now : Nat)
    (step : current.epoch = previous.epoch + 1)
    (old : effective c = previous.epoch) (unhealthy : threshold < current.price)
    (floorBound : c.floor ≤ current.time current.epoch)
    (restartBound : current.restart ≤ current.time current.epoch) :
    adverse current c threshold = current.epoch ∧
    started current c current.epoch = current.time current.epoch ∧
    elapsed current c current.epoch now = now - current.time current.epoch := by
  have nonzero : current.epoch ≠ 0 := by omega
  have diff : previous.epoch ≠ current.epoch := by omega
  simp [adverse, Nat.not_le.mpr unhealthy, old, diff, ← step, started, nonzero,
    elapsed, auctionStart, Nat.max_eq_left floorBound, Nat.max_eq_left restartBound]

theorem new_position (r : Report) (threshold : Nat) :
    effective (initialClock r) = r.epoch ∧ adverse r (initialClock r) threshold = 0 := by
  simp [initialClock, adverse, effective]

-- Projection of a healthy suffix tag on a live leaf.
def observe (r : Report) (c : Clock) (threshold : Nat) : Clock :=
  if r.price ≤ threshold then recovered c r.epoch else c

theorem healthy_observation_stamps (r : Report) (c : Clock) (threshold : Nat)
    (healthy : r.price ≤ threshold) (bounded : c.mutation ≤ r.epoch) :
    effective (observe r c threshold) = r.epoch := by
  simp [observe, healthy, recovered, effective, Nat.max_eq_left bounded]

theorem same_price_relapse (old healthy relapse : Report) (c : Clock) (threshold now : Nat)
    (same : relapse.price = old.price) (unhealthy : threshold < old.price)
    (later : old.epoch < healthy.epoch) (step : relapse.epoch = healthy.epoch + 1)
    (recovery : healthy.price ≤ threshold)
    (bounded : c.mutation ≤ healthy.epoch)
    (floorBound : c.floor ≤ relapse.time relapse.epoch)
    (restartBound : relapse.restart ≤ relapse.time relapse.epoch) :
    let next := observe healthy c threshold
    old.epoch < adverse relapse next threshold ∧
    started relapse next (adverse relapse next threshold) = relapse.time relapse.epoch ∧
    elapsed relapse next (adverse relapse next threshold) now = now - relapse.time relapse.epoch := by
  have h := next_adverse healthy relapse (observe healthy c threshold) threshold now step
    (healthy_observation_stamps healthy c threshold recovery bounded)
    (by rwa [same]) (by simpa [observe, recovery, recovered] using floorBound) restartBound
  simp only [h.1, h.2, and_true]
  omega

-- Follow the accepted reports, keeping the latest report and the live leaf clock.
def observeHistory (threshold : Nat) (reports : List Report) (current : Report) (c : Clock) :
    Report × Clock :=
  reports.foldl (fun (_, clock) r => (r, observe r clock threshold)) (current, c)

-- Each accepted report advances the epoch and retains the recorded time of the
-- first adverse observation. The position threshold is fixed over this suffix.
def AdverseSuffix (threshold firstEpoch firstTime : Nat) (previous : Report) :
    List Report → Prop
  | [] => True
  | r :: rs => r.epoch = previous.epoch + 1 ∧ threshold < r.price ∧
      r.time firstEpoch = firstTime ∧ AdverseSuffix threshold firstEpoch firstTime r rs

private theorem adverse_suffix_preserves (threshold firstEpoch firstTime : Nat)
    (reports : List Report) (current : Report) (c : Clock)
    (history : AdverseSuffix threshold firstEpoch firstTime current reports)
    (epochBound : firstEpoch ≤ current.epoch) (unhealthy : threshold < current.price)
    (recorded : current.time firstEpoch = firstTime) :
    let (latest, next) := observeHistory threshold reports current c
    next = c ∧ firstEpoch ≤ latest.epoch ∧ threshold < latest.price ∧
      latest.time firstEpoch = firstTime := by
  induction reports generalizing current with
  | nil => exact ⟨rfl, epochBound, unhealthy, recorded⟩
  | cons r rs ih =>
    rcases history with ⟨step, adversePrice, sameTime, rest⟩
    have unchanged : observe r c threshold = c := by
      simp [observe, Nat.not_le.mpr adversePrice]
    simpa only [observeHistory, List.foldl_cons, unchanged] using
      ih r rest (by omega) adversePrice sameTime

theorem continuous_relapse (recovery first : Report) (c : Clock)
    (threshold : Nat) (laterReports : List Report)
    (healthy : recovery.price ≤ threshold) (bounded : c.mutation ≤ recovery.epoch)
    (step : first.epoch = recovery.epoch + 1) (unhealthy : threshold < first.price)
    (floorBound : c.floor ≤ first.time first.epoch)
    (history : AdverseSuffix threshold first.epoch (first.time first.epoch) first laterReports) :
    let (latest, next) := observeHistory threshold (recovery :: first :: laterReports) recovery c
    let obs := adverse latest next threshold
    obs = first.epoch ∧ auctionStart latest next obs = first.time first.epoch ∧
    (∀ now, elapsed latest next obs now = now - first.time first.epoch) ∧
    started latest next obs = max (first.time first.epoch) latest.restart := by
  let stamped := observe recovery c threshold
  have stamp : effective stamped = recovery.epoch :=
    healthy_observation_stamps recovery c threshold healthy bounded
  have floor : stamped.floor ≤ first.time first.epoch := by
    simpa [stamped, observe, healthy, recovered] using floorBound
  have unchanged : observe first stamped threshold = stamped := by
    simp [observe, Nat.not_le.mpr unhealthy]
  have folded : observeHistory threshold (recovery :: first :: laterReports) recovery c =
      observeHistory threshold laterReports first stamped := by
    change observeHistory threshold laterReports first (observe first stamped threshold) = _
    rw [unchanged]
  rw [folded]
  cases result : observeHistory threshold laterReports first stamped with
  | mk latest next =>
    have preserved :=
      adverse_suffix_preserves threshold first.epoch (first.time first.epoch)
        laterReports first stamped history (Nat.le_refl _) unhealthy rfl
    rw [result] at preserved
    obtain ⟨clock, epochBound, adversePrice, recorded⟩ := preserved
    have nonzero : first.epoch ≠ 0 := by omega
    have distinct : recovery.epoch ≠ latest.epoch := by omega
    have obs : adverse latest next threshold = first.epoch := by
      simp [adverse, clock, stamp, distinct, Nat.not_le.mpr adversePrice, step]
    have start : auctionStart latest next first.epoch = first.time first.epoch := by
      simp [auctionStart, clock, recorded, Nat.max_eq_left floor]
    simp [obs, start, elapsed, started, nonzero]

-- A and B share a block. C opens the new interval. The last A arrives after
-- expiry, so the display restarts at A while compensation continues from C.
theorem relapse_abca :
    let times := fun epoch => if epoch ≤ 2 then 10 else if epoch = 3 then 20 else 4000
    let a : Report := ⟨1, 9, times, 10⟩
    let b : Report := ⟨2, 5, times, 10⟩
    let c : Report := ⟨3, 7, times, 10⟩
    let aAgain : Report := ⟨4, 9, times, 4000⟩
    let clock : Clock := ⟨0, 0, 0, 0, 0⟩
    let (_, afterA) := observeHistory 5 [a] a clock
    let (_, afterB) := observeHistory 5 [a, b] a clock
    let (_, afterC) := observeHistory 5 [a, b, c] a clock
    let (latest, afterAAgain) := observeHistory 5 [a, b, c, aAgain] a clock
    let obs := adverse latest afterAAgain 5
    adverse a afterA 5 = 1 ∧ started a afterA (adverse a afterA 5) = 10 ∧
    adverse b afterB 5 = 0 ∧ started b afterB (adverse b afterB 5) = 0 ∧
    adverse c afterC 5 = 3 ∧ started c afterC (adverse c afterC 5) = 20 ∧
    obs = 3 ∧ auctionStart latest afterAAgain obs = 20 ∧
    elapsed latest afterAAgain obs 4010 = 3990 ∧ started latest afterAAgain obs = 4000 := by
  decide

#print axioms lot_accounting
#print axioms capital_conserved
#print axioms aligned_lot_price
#print axioms split_inherits
#print axioms merge_independent
#print axioms still_distressed
#print axioms newly_distressed
#print axioms fresh_vesting
#print axioms full_vesting_requires_hour
#print axioms merge_no_faster_than_split
#print axioms healthy_merge_clears
#print axioms next_adverse
#print axioms new_position
#print axioms healthy_observation_stamps
#print axioms same_price_relapse
#print axioms continuous_relapse
#print axioms relapse_abca

end Inv10
