import Claim

namespace Inv10.TreeClock
open Comparison CommittedClaim

structure Quote where
  price : Nat
  time : Nat
  previousValidUntil : Nat

def accepted (prior : Report) (quote : Quote) : Report :=
  acceptOperatingReport prior quote.price quote.time quote.previousValidUntil

def eraseRestart (r : Report) : Report := { r with restart := 0 }

theorem erase_accepted (prior : Report) (quote : Quote) :
    eraseRestart (accepted prior quote) = record (eraseRestart prior) quote.price quote.time := by
  rfl

def Ordered (last : Nat) : List Quote → Prop
  | [] => True
  | q :: qs => last ≤ q.time ∧ Ordered q.time qs

def cohortReports (threshold : Nat) (quotes : List Quote)
    (report : Report) (clock : Clock) (last : Nat) : Report × Clock × Nat :=
  match quotes with
  | [] => (report, clock, last)
  | q :: qs =>
    let next := accepted report q
    cohortReports threshold qs next (observe next clock threshold) q.time

theorem cohort_reports_history {threshold report clock last}
    (prior : CohortHistory threshold (eraseRestart report) clock last)
    (quotes : List Quote) (ordered : Ordered last quotes) :
    let (r, c, t) := cohortReports threshold quotes report clock last
    CohortHistory threshold (eraseRestart r) c t := by
  induction quotes generalizing report clock last with
  | nil => exact prior
  | cons q qs ih =>
    obtain ⟨step, rest⟩ := ordered
    have hist := prior.accept q.price q.time step
    exact ih hist rest

def canonicalCohort (threshold cachedPrice sealedAt validUntil : Nat) (quotes : List Quote) :=
  let report := sealReport cachedPrice sealedAt validUntil
  cohortReports threshold quotes report (observe report (initialClock emptyReport) threshold) sealedAt

theorem canonical_cohort_history (threshold cachedPrice sealedAt validUntil : Nat)
    (quotes : List Quote) (ordered : Ordered sealedAt quotes) :
    let (r, c, t) := canonicalCohort threshold cachedPrice sealedAt validUntil quotes
    CohortHistory threshold (eraseRestart r) c t := by
  apply cohort_reports_history _ quotes ordered
  by_cases valid : sealedAt < validUntil
  · simpa [sealReport, valid] using!
      CohortHistory.activateFresh (threshold := threshold) sealedAt cachedPrice validUntil valid
  · have expired := Nat.le_of_not_gt valid
    simpa [sealReport, valid, eraseRestart, emptyReport, observe, initialClock, recovered] using
      CohortHistory.activateExpired (threshold := threshold) sealedAt validUntil expired

def reports (prior : Report) : List Quote → List Report
  | [] => []
  | q :: qs => let next := accepted prior q; next :: reports next qs

theorem canonical_adverse_suffix (threshold firstEpoch firstTime : Nat)
    (prior : Report) (quotes : List Quote)
    (bounded : firstEpoch ≤ prior.epoch) (stored : prior.time firstEpoch = firstTime)
    (adverseQuotes : ∀ q ∈ quotes, threshold < q.price) :
    AdverseSuffix threshold firstEpoch firstTime prior (reports prior quotes) := by
  induction quotes generalizing prior with
  | nil => trivial
  | cons q qs ih =>
    have step : (accepted prior q).epoch = prior.epoch + 1 := rfl
    have retained : (accepted prior q).time firstEpoch = firstTime := by
      have earlier : firstEpoch ≠ prior.epoch + 1 := by omega
      simpa [accepted, acceptOperatingReport, record, earlier] using stored
    refine ⟨step, adverseQuotes q (by simp), retained, ih (accepted prior q) (by omega) retained ?_⟩
    exact fun x mem => adverseQuotes x (List.mem_cons_of_mem _ mem)

theorem adverse_reports_frame (threshold epoch time : Nat) (first : Report)
    (rest : List Report) (clock : Clock)
    (suffix : AdverseSuffix threshold epoch time first rest)
    (bound : epoch ≤ first.epoch) (bad : threshold < first.price)
    (stored : first.time epoch = time) :
    let (latest, next) := observeHistory threshold rest first clock
    next = clock ∧ epoch ≤ latest.epoch ∧ threshold < latest.price ∧ latest.time epoch = time := by
  induction rest generalizing first with
  | nil => exact ⟨rfl, bound, bad, stored⟩
  | cons r rs ih =>
    obtain ⟨step, unhealthy, known, rest⟩ := suffix
    have unchanged : observe r clock threshold = clock := by
      simp [observe, Nat.not_le.mpr unhealthy]
    simpa only [observeHistory, List.foldl_cons, unchanged] using
      ih r rest (by omega) unhealthy known

-- Start with the actual healthy merge clock, then accept the first adverse
-- quote and any number of further adverse quotes, including a return in price.
theorem relapse_after_committed_merge (ctx : Context) (bidId caller : Nat) {receiver : Leaf}
    (prices : OperatingPrices ctx)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (bounded : effective receiver.clock ≤ ctx.report.epoch)
    (healthy : ctx.cachedPrice ≤ (runClaim ctx bidId caller).receiver.threshold)
    (fresh : ctx.now < ctx.validUntil)
    (first : Quote) (rest : List Quote)
    (unhealthy : (runClaim ctx bidId caller).receiver.threshold < first.price)
    (laterBad : ∀ q ∈ rest, (runClaim ctx bidId caller).receiver.threshold < q.price)
    (floorBound : (runClaim ctx bidId caller).receiver.clock.floor ≤ first.time) :
    let merged := (runClaim ctx bidId caller).receiver
    let opening := accepted ctx.report first
    let (latest, clock) := observeHistory merged.threshold (reports opening rest) opening merged.clock
    let obs := adverse latest clock merged.threshold
    obs = opening.epoch ∧ auctionStart latest clock obs = first.time ∧
    ∀ now, elapsed latest clock obs now = now - first.time := by
  let merged := (runClaim ctx bidId caller).receiver
  let opening := accepted ctx.report first
  have epoch : opening.epoch = ctx.report.epoch + 1 := rfl
  have written : opening.time opening.epoch = first.time := by
    simp [opening, accepted, acceptOperatingReport, record]
  have stamped := (fresh_healthy ctx bidId caller prices live bounded healthy fresh).1
  have suffix := canonical_adverse_suffix merged.threshold opening.epoch first.time opening rest
    (Nat.le_refl _) written laterBad
  obtain ⟨same, after, bad, stored⟩ := adverse_reports_frame merged.threshold opening.epoch
    first.time opening (reports opening rest) merged.clock suffix (Nat.le_refl _) unhealthy written
  let result := observeHistory merged.threshold (reports opening rest) opening merged.clock
  change result.2 = merged.clock at same
  change opening.epoch ≤ result.1.epoch at after
  change merged.threshold < result.1.price at bad
  change result.1.time opening.epoch = first.time at stored
  change effective merged.clock = ctx.report.epoch at stamped
  change merged.clock.floor ≤ first.time at floorBound
  change adverse result.1 result.2 merged.threshold = opening.epoch ∧
    auctionStart result.1 result.2 (adverse result.1 result.2 merged.threshold) = first.time ∧
    ∀ now, elapsed result.1 result.2 (adverse result.1 result.2 merged.threshold) now =
      now - first.time
  have distinct : ctx.report.epoch ≠ result.1.epoch := by omega
  have positive : opening.epoch ≠ 0 := by omega
  have obs : adverse result.1 result.2 merged.threshold = opening.epoch := by
    rw [same]
    simp [adverse, stamped, Nat.not_le.mpr bad, distinct, epoch]
  rw [obs, same]
  have start : auctionStart result.1 merged.clock opening.epoch = first.time := by
    simp [auctionStart, stored, Nat.max_eq_left floorBound]
  exact ⟨rfl, start, fun now => by simp [elapsed, positive, start]⟩

theorem canonical_standalone_observation (ctx : Context) (bidId caller cachedPrice sealedAt validUntil : Nat)
    (quotes : List Quote) (ordered : Ordered sealedAt quotes)
    (empty : settle (ctx.owners (ctx.auction.bids bidId).bidder) = none)
    (unhealthy : ctx.cohort.threshold < ctx.report.price)
    (represented : let (r, c, _) :=
        canonicalCohort ctx.cohort.threshold cachedPrice sealedAt validUntil quotes
      eraseRestart ctx.report = eraseRestart r ∧ (touch ctx.cohort).clock = c) :
    let result := runClaim ctx bidId caller
    let obs := adverse ctx.report result.receiver.clock result.receiver.threshold
    obs = effective (touch ctx.cohort).clock + 1 ∧ obs ≠ 0 ∧ obs ≤ ctx.report.epoch := by
  -- Project the canonical execution once, and transfer through the
  -- observation-only report equality, which erases the display restart.
  generalize trace : canonicalCohort ctx.cohort.threshold cachedPrice sealedAt validUntil quotes =
    result at represented
  obtain ⟨report, clock, time⟩ := result
  have hist := canonical_cohort_history ctx.cohort.threshold cachedPrice sealedAt validUntil quotes ordered
  rw [trace] at hist
  obtain ⟨reportEq, clockEq⟩ := represented
  have history : CohortHistory ctx.cohort.threshold (eraseRestart ctx.report)
      (touch ctx.cohort).clock time := by
    rwa [reportEq, clockEq]
  have result := standalone_observation history unhealthy
  obtain ⟨_, _, threshold, copied⟩ := standalone_frame ctx bidId caller empty
  dsimp only at threshold copied ⊢
  rw [threshold, copied]
  exact ⟨result.1, result.2.1, result.2.2.1⟩

#print axioms canonical_standalone_observation
#print axioms erase_accepted
#print axioms cohort_reports_history
#print axioms canonical_cohort_history
#print axioms canonical_adverse_suffix
#print axioms adverse_reports_frame
#print axioms relapse_after_committed_merge

end Inv10.TreeClock
