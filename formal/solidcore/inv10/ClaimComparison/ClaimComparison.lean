import PublicClaim

namespace Inv10.ClaimComparison
open Comparison CommittedClaim ClaimSettlement TreeClock TreeClock.CohortClock

-- Keep admission, clearing, cohort, target, penalties and checkpoint fixed.
def bidderAlone (s : State) (bidId : Nat) : State :=
  { s with context := withoutSlot s.context bidId }

theorem alone_empty (s : State) (bidId : Nat) :
    settle ((context (bidderAlone s bidId)).owners ((context s).auction.bids bidId).bidder) = none := by
  simp [context, bidderAlone, withoutSlot, settle]

theorem alone_run (s : State) (bidId caller : Nat) :
    runClaim (context (bidderAlone s bidId)) bidId caller =
      runClaim (withoutSlot (context s) bidId) bidId caller := by
  have empty : settle ((withoutSlot (context s) bidId).owners ((context s).auction.bids bidId).bidder) = none := by
    simp [withoutSlot, settle]
  unfold runClaim
  dsimp only
  have noReceiver : settle ((context (bidderAlone s bidId)).owners
      (((context (bidderAlone s bidId)).auction.bids bidId).bidder)) = none := alone_empty s bidId
  have noSlot : settle ((withoutSlot (context s) bidId).owners
      (((withoutSlot (context s) bidId).auction.bids bidId).bidder)) = none := empty
  rw [noReceiver, noSlot]
  have sameTarget : ((context (bidderAlone s bidId)).owners
        (((context (bidderAlone s bidId)).auction.bids bidId).bidder)).target =
      ((withoutSlot (context s) bidId).owners
        (((withoutSlot (context s) bidId).auction.bids bidId).bidder)).target := by
    simp [context, bidderAlone, withoutSlot]
  rw [sameTarget]
  rfl

theorem alone_winner {s : State} {bidId : Nat} (win : Winning (context s) bidId) :
    Winning (context (bidderAlone s bidId)) bidId :=
  ⟨win.bidder, win.positive, win.fits, win.rep, win.commitment, win.multiplier,
    win.aligned, win.gridCapital, win.gridPrice, win.prices⟩

-- Both calls consume the same positive recorded fill, including the cohort
-- debit and the fee bid identity. The hypothetical call changes one pointer.
theorem recorded_claim_pair {s : State} {bidId caller : Nat}
    (win : Winning (context s) bidId) (first : s.claimed bidId = false) :
    let ctx := context s
    let fill := filled ctx.auction (ctx.auction.bids bidId)
    let actual := runClaim ctx bidId caller
    let alone := runClaim (context (bidderAlone s bidId)) bidId caller
    0 < fill ∧ actual.share = lots fill ctx.auction.perLot ∧ alone.share = actual.share ∧
    actual.adapter = alone.adapter ∧ actual.cohortId = alone.cohortId ∧ actual.bidder = alone.bidder ∧
    actual.feeBidId = bidId ∧ alone.feeBidId = bidId ∧
    (claimOne s bidId caller).2.context.remaining = ctx.remaining - fill ∧
    (claimOne (bidderAlone s bidId) bidId caller).2.context.remaining = ctx.remaining - fill := by
  obtain ⟨_, _, _, fee, _, _, positive, share, remaining, _, _⟩ :=
    recorded_winning_write (caller := caller) win first
  obtain ⟨_, _, _, soloFee, _, _, _, soloShare, soloRemaining, _, _⟩ :=
    recorded_winning_write (caller := caller) (alone_winner win) first
  exact ⟨positive, share, soloShare.trans share.symm, rfl, rfl, rfl, fee, soloFee, remaining, soloRemaining⟩

-- Connect the cohort detach to the same storage projection used by the public call.
theorem history_at_checkpoint {s : State} {key : Key} {tree root : Tree}
    {quotes : List Quote} {price sealed deadline : Nat} {path : List Bool}
    {taken : Row} {rest : Option Tree}
    (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price sealed deadline) (sealRoot price sealed deadline tree)
      quotes (context s).report root)
    (orderedQuotes : Ordered sealed quotes)
    (unique : UniqueRows root) (take : remove 0 path root = some (taken, rest))
    (identity : taken.1.id = key.id)
    (projection : atTouch (context s) (context s).report taken = context s) :
    let ctx := context s
    let last := (canonicalCohort ctx.cohort.threshold price sealed deadline quotes).2.2
    CohortHistory ctx.cohort.threshold (eraseRestart ctx.report) (touch ctx.cohort).clock last := by
  have represented := claim_history (ctx := context s) imported ordered steps unique take identity
  rw [projection] at represented
  have hist := canonical_cohort_history (context s).cohort.threshold price sealed deadline quotes orderedQuotes
  let canonical := canonicalCohort (context s).cohort.threshold price sealed deadline quotes
  have fields : (context s).report = canonical.1 ∧ (touch (context s).cohort).clock = canonical.2.1 :=
    represented
  change CohortHistory _ _ _ canonical.2.2
  rw [fields.1, fields.2]
  change CohortHistory (context s).cohort.threshold (eraseRestart canonical.1) canonical.2.1 canonical.2.2
  have project (result : Report × Clock × Nat)
      (h : let (r, c, t) := result; CohortHistory (context s).cohort.threshold (eraseRestart r) c t) :
      CohortHistory (context s).cohort.threshold (eraseRestart result.1) result.2.1 result.2.2 := by
    obtain ⟨r, c, t⟩ := result
    exact h
  exact project canonical hist

theorem merged_read {s : State} {bidId caller : Nat} {receiver : Leaf}
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver) :
    let ctx := context s
    let bidder := (ctx.auction.bids bidId).bidder
    let result := claimOne s bidId caller
    let out := (runClaim ctx bidId caller).receiver
    result.1 = (ctx.owners bidder).id ∧
    readOwner result.2 bidder = readClock ctx.report ctx.now out (adverse ctx.report out.clock out.threshold) := by
  obtain ⟨selected, capital, _, clock⟩ := merge_frame (context s) bidId caller live
  have writes := first_claim_writes (caller := caller) win first
  dsimp only at selected capital clock writes ⊢
  have nonzero : (runClaim (context s) bidId caller).id ≠ 0 := by
    rw [selected]
    unfold settle at live
    split at live
    · contradiction
    · omega
  have positive : 0 < (runClaim (context s) bidId caller).receiver.capital.commitment := by
    rw [capital]
    have := settled_live live
    simp [move]
    omega
  have receiverPenalty :
      let slot := (context s).owners ((context s).auction.bids bidId).bidder
      s.penalties slot.id = ⟨receiver.clock.penaltyTime, receiver.clock.paid⟩ := by
    unfold settle at live
    split at live
    · contradiction
    · rw [← Option.some.inj live]
      rfl
  have penalty : (claimOne s bidId caller).2.penalties (claimOne s bidId caller).1 =
      ⟨(runClaim (context s) bidId caller).receiver.clock.penaltyTime,
        (runClaim (context s) bidId caller).receiver.clock.paid⟩ := by
    rw [writes.1, clock]
    have mapRead :
        (claimOne s bidId caller).2.penalties (runClaim (context s) bidId caller).id =
          if effective receiver.clock = (context s).report.epoch ∧
              (runClaim (context s) bidId caller).receiver.threshold < (context s).report.price
          then ⟨0, 0⟩ else s.penalties (runClaim (context s) bidId caller).id := by
      simp only [claimOne, first, Bool.false_eq_true, ite_false, Nat.ne_of_gt win.positive, live]
      split <;> simp [writeKey]
    rw [mapRead]
    simp only [sourceMergeClock]
    split
    · split <;> rfl
    · rw [selected, receiverPenalty]
      split <;> rfl
  exact ⟨writes.1.trans selected, poststate_read win first nonzero positive penalty⟩

-- The elapsed getter at a later timestamp, with its underlying storage framed.
def readAt (s : State) (bidder now : Nat) (_ordered : s.context.now ≤ now) : LiquidationRead :=
  readOwner { s with context := { s.context with now := now } } bidder

theorem readAt_elapsed (s : State) (bidder now : Nat) (ordered : s.context.now ≤ now) :
    (readAt s bidder now ordered).elapsed =
      if (readOwner s bidder).observation = 0 then 0 else now - (readOwner s bidder).auctionStart := by
  -- The observation and auction start do not depend on the read timestamp.
  have clock_elapsed (r : Report) (before now : Nat) (leaf : Leaf) (obs : Nat) :
      (readClock r now leaf obs).elapsed =
        if (readClock r before leaf obs).observation = 0 then 0 else now - (readClock r before leaf obs).auctionStart := by
    by_cases zero : obs = 0 <;> simp [readClock, elapsed, zero]
  unfold readAt readOwner
  exact clock_elapsed _ _ _ _ _

theorem claimOne_now (s : State) (bidId caller : Nat) :
    (claimOne s bidId caller).2.context.now = s.context.now := by
  unfold claimOne
  split
  · rfl
  · dsimp only
    split <;> rfl

theorem matched_claim_reads {s : State} {bidId caller last : Nat} {receiver : Leaf}
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver)
    (history : CohortHistory (context s).cohort.threshold
      (eraseRestart (context s).report) (touch (context s).cohort).clock last)
    (ordered : last ≤ s.context.now) (restart : s.context.report.restart ≤ s.context.now)
    (accepted : AcceptedReceiver (context s) bidId)
    (before : receiver.threshold = maxPrice receiver.capital (context s).multiplier)
    (healthy : s.context.report.price ≤ receiver.threshold)
    (after : (runClaim (context s) bidId caller).receiver.threshold < s.context.report.price)
    (cohortAllocated : s.context.cohortId ≤ s.context.lastId)
    (defaultPenalty : s.penalties (s.context.lastId + 1) = ⟨0, 0⟩) :
    let ctx := context s
    let bidder := (ctx.auction.bids bidId).bidder
    let merged := claimOne s bidId caller
    let alone := claimOne (bidderAlone s bidId) bidId caller
    let actual := readOwner merged.2 bidder
    let hypothetical := readOwner alone.2 bidder
    merged.1 = (ctx.owners bidder).id ∧ alone.1 = ctx.lastId + 1 ∧
    (runClaim ctx bidId caller).share = (runClaim (context (bidderAlone s bidId)) bidId caller).share ∧
    actual = ⟨ctx.report.epoch, ctx.now, ctx.now, 0, 0⟩ ∧
    hypothetical.observation ≠ 0 ∧ hypothetical.auctionStart ≤ ctx.now ∧ hypothetical.paid = 0 ∧
    hypothetical.observation = effective (touch ctx.cohort).clock + 1 ∧
    ∀ now principal (afterClaim : ctx.now ≤ now),
      (readAt merged.2 bidder now (by rw [claimOne_now]; exact afterClaim)).elapsed = now - ctx.now ∧
      min (readAt merged.2 bidder now (by rw [claimOne_now]; exact afterClaim)).elapsed auctionDuration ≤
        min (readAt alone.2 bidder now (by rw [claimOne_now]; exact afterClaim)).elapsed auctionDuration ∧
      vested principal 0 (readAt merged.2 bidder now (by rw [claimOne_now]; exact afterClaim)).elapsed ≤
        vested principal 0 (readAt alone.2 bidder now (by rw [claimOne_now]; exact afterClaim)).elapsed := by
  let ctx := context s
  let out := (runClaim ctx bidId caller).receiver
  let other := (runClaim (withoutSlot ctx bidId) bidId caller).receiver
  let obs := adverse ctx.report other.clock other.threshold
  have empty := alone_empty s bidId
  have solo := standalone_receiver (caller := caller) (alone_winner win) first empty cohortAllocated
    defaultPenalty history
  have ⟨selected, actual⟩ := merged_read (caller := caller) win first live
  have soloFrame := standalone_frame (context (bidderAlone s bidId)) bidId caller empty
  dsimp only at soloFrame selected actual
  have soloId : (claimOne (bidderAlone s bidId) bidId caller).1 = ctx.lastId + 1 := by
    have := first_claim_writes (caller := caller) (alone_winner win) first
    exact this.1.trans soloFrame.1
  have soloFull : readOwner (claimOne (bidderAlone s bidId) bidId caller).2 (ctx.auction.bids bidId).bidder =
      readClock ctx.report ctx.now other obs := by
    have nonzero : (runClaim (context (bidderAlone s bidId)) bidId caller).id ≠ 0 := by
      rw [soloFrame.1]
      omega
    have capital : 0 < (runClaim (context (bidderAlone s bidId)) bidId caller).receiver.capital.commitment := by
      rw [soloFrame.2.1]
      exact Nat.mul_pos win.positive win.commitment
    have penalty : (claimOne (bidderAlone s bidId) bidId caller).2.penalties
        (claimOne (bidderAlone s bidId) bidId caller).1 =
      ⟨(runClaim (context (bidderAlone s bidId)) bidId caller).receiver.clock.penaltyTime,
        (runClaim (context (bidderAlone s bidId)) bidId caller).receiver.clock.paid⟩ := by
      have unchanged : (claimOne (bidderAlone s bidId) bidId caller).2.penalties = s.penalties := by
        have unclaimed : (bidderAlone s bidId).claimed bidId = false := first
        have positive : 0 < filled (context (bidderAlone s bidId)).auction
            ((context (bidderAlone s bidId)).auction.bids bidId) := win.positive
        have noReceiver : settle ((context (bidderAlone s bidId)).owners
            ((context (bidderAlone s bidId)).auction.bids bidId).bidder) = none := empty
        simp only [claimOne, unclaimed, Bool.false_eq_true, ite_false, Nat.ne_of_gt positive, noReceiver]
        rfl
      rw [unchanged, soloId, soloFrame.2.2.2]
      exact defaultPenalty
    have read := poststate_read (caller := caller) (alone_winner win) first nonzero capital penalty
    dsimp only at read
    rw [alone_run] at read
    exact read
  have compare := fun now principal => fresh_distress_same_winner win caller caller last now principal
    live history ordered restart accepted before healthy after
  obtain ⟨_, _, _, sameShare, _, nonzero, seen, epoch, display, paidOut, age, _, _⟩ := compare ctx.now 0
  have positiveEpoch : ctx.report.epoch ≠ 0 := by
    obtain ⟨prior, slot, price, time, report, tagged, priceHealthy, bounded⟩ := accepted
    rw [show ctx.report = (context s).report from rfl, report]
    simp [record]
  have openTime : auctionStart ctx.report out.clock ctx.report.epoch = ctx.now := by
    have stamp := latest_healthy_receiver accepted live
    have clock := (merge_frame ctx bidId caller live).2.2.2
    have latest := Nat.le_trans ((history_bounds history).2.2.2 _ (Nat.le_refl _)) ordered
    change out.clock = _ at clock
    rw [clock, merge_clock_on_source_domain win.prices]
    change (runClaim ctx bidId caller).receiver.threshold < ctx.report.price at after
    change effective receiver.clock = ctx.report.epoch at stamp
    change ctx.report.time ctx.report.epoch ≤ ctx.now at latest
    simp [ctx, mergeClock, stamp, after, Nat.not_le.mpr after, auctionStart, Nat.max_eq_right latest]
  have soloStart : auctionStart ctx.report other.clock obs = ctx.report.time obs := by
    change auctionStart ctx.report (runClaim (withoutSlot ctx bidId) bidId caller).receiver.clock obs = _
    rw [← alone_run, soloFrame.2.2.2]
    simp [auctionStart, splitClock]
  have actualEq : readOwner (claimOne s bidId caller).2 (ctx.auction.bids bidId).bidder =
      ⟨ctx.report.epoch, ctx.now, ctx.now, 0, 0⟩ := by
    rw [actual, epoch]
    change readClock ctx.report ctx.now out ctx.report.epoch = _
    change started ctx.report out.clock ctx.report.epoch = ctx.now at display
    change paid ctx.report out.clock ctx.report.epoch = 0 at paidOut
    change elapsed ctx.report out.clock ctx.report.epoch ctx.now = ctx.now - ctx.now at age
    simp [readClock, positiveEpoch, openTime, display, paidOut, age]
  change obs ≠ 0 at nonzero
  change ctx.report.time obs ≤ ctx.now at seen
  have soloPaid : (readOwner (claimOne (bidderAlone s bidId) bidId caller).2
      (ctx.auction.bids bidId).bidder).paid = 0 := solo.2.2.2.2.2
  dsimp only
  refine ⟨selected, soloId, ?_, actualEq, ?_, ?_, soloPaid, ?_, ?_⟩
  · rw [alone_run]
    exact sameShare
  · change (readOwner _ (ctx.auction.bids bidId).bidder).observation ≠ 0
    rw [soloFull]
    exact nonzero
  · change (readOwner _ (ctx.auction.bids bidId).bidder).auctionStart ≤ ctx.now
    rw [soloFull]
    simpa only [readClock, ite_eq_right nonzero, soloStart] using seen
  · change (readOwner _ (ctx.auction.bids bidId).bidder).observation = _
    rw [soloFull]
    change obs = effective (touch ctx.cohort).clock + 1
    have soloClock : other.clock = splitClock (touch ctx.cohort).clock := by
      change (runClaim (withoutSlot ctx bidId) bidId caller).receiver.clock = _
      rw [← alone_run]
      exact soloFrame.2.2.2
    change adverse ctx.report other.clock other.threshold ≠ 0 at nonzero
    change adverse ctx.report other.clock other.threshold = _
    rw [soloClock] at nonzero ⊢
    unfold adverse at nonzero ⊢
    split
    · rename_i inactive
      rw [ite_eq_left inactive] at nonzero
      exact False.elim (nonzero rfl)
    · exact rfl
  intro now principal afterClaim
  have actualAge := readAt_elapsed (claimOne s bidId caller).2 (ctx.auction.bids bidId).bidder now (by rw [claimOne_now]; exact afterClaim)
  rw [actualEq] at actualAge
  simp only [positiveEpoch, ite_false] at actualAge
  have aloneAge := readAt_elapsed (claimOne (bidderAlone s bidId) bidId caller).2 (ctx.auction.bids bidId).bidder now (by rw [claimOne_now]; exact afterClaim)
  rw [soloFull] at aloneAge
  simp only [readClock, nonzero, ite_false, soloStart] at aloneAge
  refine ⟨actualAge, ?_, ?_⟩
  · rw [actualAge, aloneAge]
    have ageOrder := Nat.sub_le_sub_left seen now
    omega
  · rw [actualAge, aloneAge]
    have result := (compare now principal).2.2.2.2.2.2.2.2.2.2
    have bound := result.2.1
    rw [result.1] at bound
    change vested principal 0 (now - ctx.now) ≤ vested principal 0 (elapsed ctx.report other.clock obs now) at bound
    simpa only [elapsed, nonzero, ite_false, soloStart] using bound

-- Takeover captures age and the paid record before cure, then uses the
-- principal read after cure. The argument here is that later principal.
theorem fresh_read_reward {s : State} {bidder opened : Nat}
    (snapshot : readOwner s bidder = ⟨opened, s.context.now, s.context.now, 0, 0⟩)
    (adverseRead : opened ≠ 0) (principal : Nat) :
    takeRewardBudget principal (readOwner s bidder).paid (readOwner s bidder).elapsed = 0 ∧
    (∀ age, 0 < principal → age < auctionDuration →
      takeRewardBudget principal (readAt s bidder (s.context.now + age) (Nat.le_add_right ..)).paid
        (readAt s bidder (s.context.now + age) (Nat.le_add_right ..)).elapsed < principal) ∧
    takeRewardBudget principal (readAt s bidder (s.context.now + auctionDuration) (Nat.le_add_right ..)).paid
      (readAt s bidder (s.context.now + auctionDuration) (Nat.le_add_right ..)).elapsed = principal := by
  have ageRead (age : Nat) : (readAt s bidder (s.context.now + age) (Nat.le_add_right ..)).elapsed = age := by
    rw [readAt_elapsed, snapshot]
    simp [adverseRead]
  have paidRead (now : Nat) (ordered : s.context.now ≤ now) : (readAt s bidder now ordered).paid = 0 := by
    change (readOwner s bidder).paid = 0
    rw [snapshot]
  refine ⟨?_, ?_, ?_⟩
  · rw [snapshot]
    exact (fresh_vesting principal 0 0 (Nat.le_refl _)).1
  · intro age positive early
    rw [ageRead, paidRead]
    simpa only [takeRewardBudget, Nat.sub_zero] using full_vesting_requires_hour principal age positive early
  · rw [ageRead, paidRead]
    simpa only [takeRewardBudget, Nat.sub_zero] using (fresh_vesting principal 0 0 (Nat.le_refl _)).2.2

-- Fresh price validity is the extra guard for the ledger's healthy clear.
theorem healthy_claim_read {s : State} {bidId caller : Nat} {receiver : Leaf}
    (win : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver)
    (bounded : effective receiver.clock ≤ s.context.report.epoch)
    (healthy : s.context.cachedPrice ≤ (runClaim (context s) bidId caller).receiver.threshold)
    (fresh : s.context.now < s.context.validUntil) :
    let ctx := context s
    let out := (runClaim ctx bidId caller).receiver
    let result := claimOne s bidId caller
    result.1 = (ctx.owners (ctx.auction.bids bidId).bidder).id ∧
    effective out.clock = ctx.report.epoch ∧
    let actual := readOwner result.2 (ctx.auction.bids bidId).bidder
    actual.observation = 0 ∧ actual.auctionStart = 0 ∧ actual.displayStart = 0 ∧ actual.elapsed = 0 := by
  have ⟨id, actual⟩ := merged_read (caller := caller) win first live
  have ⟨stamp, obs, start, age⟩ := fresh_healthy (context s) bidId caller win.prices live bounded healthy fresh
  refine ⟨id, stamp, ?_⟩
  dsimp only at actual obs start age ⊢
  rw [actual, obs]
  simp [readClock, started, elapsed]

-- A later checkpoint represents the same owner pointer and the report-only
-- evolution of the credited leaf. The suffix theorem identifies first relapse.
theorem same_price_relapse_read {s later : State} {bidId caller : Nat}
    (win : Winning (context s) bidId) (firstClaim : s.claimed bidId = false)
    (recoveryQuote firstQuote : Quote) (rest : List Quote)
    (ordered : Ordered s.context.now (recoveryQuote :: firstQuote :: rest))
    (through : ∀ q ∈ recoveryQuote :: firstQuote :: rest, q.time ≤ later.context.now)
    (healthy : recoveryQuote.price ≤ (runClaim (context s) bidId caller).receiver.threshold)
    (bounded : (runClaim (context s) bidId caller).receiver.clock.mutation ≤ s.context.report.epoch + 1)
    (unhealthy : (runClaim (context s) bidId caller).receiver.threshold < firstQuote.price)
    (floorBound : (runClaim (context s) bidId caller).receiver.clock.floor ≤ firstQuote.time)
    (laterBad : ∀ q ∈ rest, (runClaim (context s) bidId caller).receiver.threshold < q.price)
    (snapshot :
      let out := (runClaim (context s) bidId caller).receiver
      let bidder := ((context s).auction.bids bidId).bidder
      let observed := observeHistory out.threshold
        (reports s.context.report (recoveryQuote :: firstQuote :: rest)) s.context.report out.clock
      later.context.report = observed.1 ∧
      (later.context.owners bidder).id = (claimOne s bidId caller).1 ∧
      settle ((context later).owners bidder) = some { out with clock := observed.2 })
    (samePrice : later.context.report.price = s.context.report.price) :
    let bidder := ((context s).auction.bids bidId).bidder
    let read := readOwner later bidder
    (later.context.owners bidder).id = ((claimOne s bidId caller).2.context.owners bidder).id ∧
    s.context.now ≤ later.context.now ∧
    s.context.report.epoch < read.observation ∧ read.observation = s.context.report.epoch + 2 ∧
    read.auctionStart = firstQuote.time ∧ firstQuote.time ≤ later.context.now ∧
    read.elapsed = later.context.now - firstQuote.time := by
  let out := (runClaim (context s) bidId caller).receiver
  let recovery := accepted s.context.report recoveryQuote
  let first := accepted recovery firstQuote
  let suffix := reports first rest
  let observed := observeHistory out.threshold (recovery :: first :: suffix) recovery out.clock
  have written : first.time first.epoch = firstQuote.time := by
    simp [first, accepted, acceptOperatingReport, record]
  have history := canonical_adverse_suffix out.threshold first.epoch firstQuote.time first rest
    (Nat.le_refl _) written laterBad
  rw [← written] at history
  have floor : out.clock.floor ≤ first.time first.epoch := written ▸ floorBound
  have afterClaim : s.context.report.epoch < recovery.epoch := Nat.lt_succ_self _
  have startBound := through firstQuote (by simp)
  have claimBeforeRead := Nat.le_trans ordered.1 (through recoveryQuote (by simp))
  obtain ⟨report, pointer, leaf⟩ := snapshot
  have reads := prestate_read leaf
  have writes := first_claim_writes (caller := caller) win firstClaim
  have result := return_after_recovery s.context.report recovery first out.clock out.threshold suffix
    afterClaim healthy bounded rfl unhealthy floor history (report ▸ samePrice)
  have timing : let obs := adverse observed.1 observed.2 out.threshold
      s.context.report.epoch < obs ∧ obs = first.epoch ∧
      auctionStart observed.1 observed.2 obs = first.time first.epoch ∧
      (∀ now, elapsed observed.1 observed.2 obs now = now - first.time first.epoch) := by
    exact result.2
  have nonzero : adverse observed.1 observed.2 out.threshold ≠ 0 := by
    have := timing.1
    omega
  dsimp only
  rw [reads, report]
  exact ⟨pointer.trans writes.2.1.symm, claimBeforeRead, timing.1, timing.2.1,
    by
      change (if adverse observed.1 observed.2 out.threshold = 0 then 0
        else auctionStart observed.1 observed.2 (adverse observed.1 observed.2 out.threshold)) = _
      rw [ite_eq_right nonzero]
      exact timing.2.2.1.trans written,
    startBound, by rw [← written]; exact timing.2.2.2 _⟩

#print axioms alone_empty
#print axioms alone_run
#print axioms alone_winner
#print axioms recorded_claim_pair
#print axioms history_at_checkpoint
#print axioms merged_read
#print axioms readAt_elapsed
#print axioms claimOne_now
#print axioms matched_claim_reads
#print axioms fresh_read_reward
#print axioms healthy_claim_read
#print axioms same_price_relapse_read
end Inv10.ClaimComparison
