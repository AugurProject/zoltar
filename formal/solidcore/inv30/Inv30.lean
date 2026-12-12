import Std

namespace Inv30

abbrev Address := Nat
abbrev ReportId := Nat

def ceilDiv (n d : Nat) : Nat := (n + d - 1) / d

def conservative (price uncertainty : Nat) : Nat :=
  ceilDiv (price * 10000000) (10000000 - uncertainty)

structure Candidate where
  sponsor : Address
  outcome : Nat
  hasEscrow : Bool
  maxBaseFee : Nat
  reportedAt : Nat
  amount1 : Nat
  amount2 : Nat

def reportFloor (candidate : Candidate) (uncertainty : Nat) : Nat :=
  conservative (candidate.amount2 * 10^18 / candidate.amount1) uncertainty

structure FundingPrice where
  floor : Nat
  epoch : Nat

structure Ledger where
  canonical : Nat
  epoch : Nat
  funding : Address → FundingPrice

structure Feed where
  epoch : Nat
  timestamp : Nat
  uncertainty : Nat
  settlementTime : Nat
  validityWindow : Nat
  minimumCollateral : Nat
  candidates : ReportId → Candidate

def ownerPrice (ledger : Ledger) (owner : Address) : Nat :=
  let funding := ledger.funding owner
  if funding.epoch = ledger.epoch then max ledger.canonical funding.floor else ledger.canonical

def capitalOwner (ledger caller reportOwner : Address) : Address :=
  if caller = ledger ∧ reportOwner ≠ 0 then reportOwner else caller

def postGrowthExposure (demand total old commitment : Nat) : Nat :=
  max demand (total - old + commitment)

def eligible (feed : Feed) (candidate : Candidate) (exposure now baseFee : Nat) : Prop :=
  let priceTime := candidate.reportedAt + feed.settlementTime
  candidate.hasEscrow = true ∧ candidate.outcome = 1 ∧ baseFee ≤ candidate.maxBaseFee ∧
    priceTime ≠ 0 ∧ now < priceTime + feed.validityWindow ∧
    feed.minimumCollateral + ceilDiv exposure 100 ≤ candidate.amount1

instance (feed : Feed) (candidate : Candidate) (exposure now baseFee : Nat) :
    Decidable (eligible feed candidate exposure now baseFee) := by
  unfold eligible
  infer_instance

def reportAuthorization (feed : Feed) (reportId : ReportId)
    (exposure now baseFee : Nat) : Option (Nat × Nat) :=
  if eligible feed (feed.candidates reportId) exposure now baseFee then
    some (reportFloor (feed.candidates reportId) feed.uncertainty, feed.epoch)
  else none

def install (ledger : Ledger) (owner : Address) (floor epoch : Nat) : Ledger :=
  { ledger with funding := fun query =>
      if query = owner then ⟨max (ownerPrice ledger owner) floor, epoch⟩
      else ledger.funding query }

/-- Projection of the report-backed, nondecreasing commitment branch. -/
def grow (feed : Feed) (ledger : Ledger) (owner : Address) (reportId : ReportId)
    (demand total old commitment now baseFee : Nat) : Option Ledger :=
  if commitment < old then none else
    match reportAuthorization feed reportId (postGrowthExposure demand total old commitment) now baseFee with
    | none => none
    | some (price, epoch) =>
      if epoch = ledger.epoch then some (install ledger owner price epoch) else none

/-- Projection after feed acceptance and a successful canonical checkpoint, if any. -/
def complete (feed : Feed) (ledger : Ledger) (accepted : Bool)
    (priceTime price : Nat) : Nat × Ledger :=
  if accepted = true ∧ feed.timestamp < priceTime then
    let epoch := feed.epoch + 1
    (epoch, { ledger with epoch := epoch, canonical := conservative price feed.uncertainty })
  else (feed.epoch, ledger)

def requiredRep (commitment price multiplier health : Nat) : Nat :=
  let base := ceilDiv (commitment * price) (10^18)
  let secured := ceilDiv (base * multiplier) 10000
  ceilDiv (secured * health) 10000

/-- The selected price in the pledged branch after the free-REP split. -/
def pledgedWithdrawalMinimum (ledger : Ledger) (owner : Address)
    (commitment multiplier health : Nat) : Nat :=
  requiredRep commitment (ownerPrice ledger owner) multiplier health

/-- The REP guard once the withdrawal reaches the pledged branch. -/
def pledgedRepGuard (ledger : Ledger) (owner : Address)
    (positionRep pledged commitment multiplier health : Nat) : Prop :=
  pledged ≤ positionRep ∧
    pledgedWithdrawalMinimum ledger owner commitment multiplier health ≤ positionRep - pledged

theorem batch_owner (ledger : Address) (candidate : Candidate) (h : candidate.sponsor ≠ 0) :
    capitalOwner ledger ledger candidate.sponsor = candidate.sponsor := by
  simp [capitalOwner, h]

theorem direct_owner (ledger caller : Address) :
    capitalOwner ledger caller 0 = caller := by
  simp [capitalOwner]

theorem growth_binds_report_and_epoch
    {feed : Feed} {ledger after : Ledger} {owner : Address} {reportId : ReportId}
    {demand total old commitment now baseFee : Nat}
    (h : grow feed ledger owner reportId demand total old commitment now baseFee = some after) :
    (feed.candidates reportId).outcome = 1 ∧ feed.epoch = ledger.epoch ∧
    after = install ledger owner (reportFloor (feed.candidates reportId) feed.uncertainty) feed.epoch := by
  unfold grow reportAuthorization at h
  split at h
  · simp at h
  · by_cases proofEligible : eligible feed (feed.candidates reportId)
        (postGrowthExposure demand total old commitment) now baseFee
    · simp only [ite_eq_left proofEligible] at h
      split at h
      · exact ⟨proofEligible.2.1, ‹feed.epoch = ledger.epoch›, (Option.some.inj h).symm⟩
      · simp at h
    · simp [proofEligible] at h

theorem installed_slot (ledger : Ledger) (owner : Address) (floor epoch : Nat) :
    (install ledger owner floor epoch).funding owner = ⟨max (ownerPrice ledger owner) floor, epoch⟩ := by
  simp [install]

theorem installed_price (ledger : Ledger) (owner : Address) (floor : Nat) :
    ownerPrice (install ledger owner floor ledger.epoch) owner =
      max (ownerPrice ledger owner) floor := by
  have lower : ledger.canonical ≤ ownerPrice ledger owner := by
    unfold ownerPrice
    dsimp only
    split
    · exact Nat.le_max_left ..
    · exact Nat.le_refl _
  have selected : ownerPrice (install ledger owner floor ledger.epoch) owner =
      max ledger.canonical (max (ownerPrice ledger owner) floor) := by
    unfold ownerPrice
    rw [installed_slot]
    simp [install, ownerPrice]
  rw [selected]
  exact Nat.max_eq_right (Nat.le_trans lower (Nat.le_max_left ..))

theorem other_owner (ledger : Ledger) (owner other : Address) (floor epoch : Nat)
    (h : other ≠ owner) :
    ownerPrice (install ledger owner floor epoch) other = ownerPrice ledger other := by
  simp [ownerPrice, install, h]

theorem sponsor_withdrawal
    {feed : Feed} {ledger after : Ledger} {batchId reportId : ReportId}
    {ledgerAddress demand total old newCommitment now baseFee commitment multiplier health : Nat}
    (sponsorNonzero : (feed.candidates batchId).sponsor ≠ 0)
    (h : grow feed ledger (capitalOwner ledgerAddress ledgerAddress (feed.candidates batchId).sponsor)
      reportId demand total old newCommitment now baseFee = some after) :
    let sponsor := (feed.candidates batchId).sponsor
    let floor := reportFloor (feed.candidates reportId) feed.uncertainty
    (feed.candidates reportId).outcome = 1 ∧
    after.funding sponsor = ⟨max (ownerPrice ledger sponsor) floor, ledger.epoch⟩ ∧
    pledgedWithdrawalMinimum after sponsor commitment multiplier health =
      requiredRep commitment (max (ownerPrice ledger sponsor) floor) multiplier health := by
  rw [batch_owner _ _ sponsorNonzero] at h
  obtain ⟨accepted, epoch, result⟩ := growth_binds_report_and_epoch h
  dsimp only
  rw [result, epoch, installed_slot, pledgedWithdrawalMinimum, installed_price]
  exact ⟨accepted, rfl, rfl⟩

theorem equal_time_preserves_epoch (feed : Feed) (ledger : Ledger) (price : Nat) :
    complete feed ledger true feed.timestamp price = (feed.epoch, ledger) := by
  simp [complete]

theorem equal_time_batch_growth_preserves_floor
    {feed : Feed} {ledger after : Ledger} {batchId reportId : ReportId}
    {ledgerAddress demand total old commitment now baseFee price : Nat}
    (sponsorNonzero : (feed.candidates batchId).sponsor ≠ 0)
    (growth : grow feed (complete feed ledger true feed.timestamp price).2
      (capitalOwner ledgerAddress ledgerAddress (feed.candidates batchId).sponsor)
      reportId demand total old commitment now baseFee = some after) :
    let sponsor := (feed.candidates batchId).sponsor
    let floor := reportFloor (feed.candidates reportId) feed.uncertainty
    after.epoch = ledger.epoch ∧
    after.funding sponsor = ⟨max (ownerPrice ledger sponsor) floor, ledger.epoch⟩ ∧
    ownerPrice ledger sponsor ≤ ownerPrice after sponsor := by
  rw [equal_time_preserves_epoch, batch_owner _ _ sponsorNonzero] at growth
  obtain ⟨_, epoch, result⟩ := growth_binds_report_and_epoch growth
  dsimp only
  rw [result, epoch, installed_slot, installed_price]
  exact ⟨rfl, rfl, Nat.le_max_left ..⟩

theorem later_epoch_ignores_saved_floor (ledger : Ledger) (owner : Address)
    (saved : (ledger.funding owner).epoch < ledger.epoch) :
    ownerPrice ledger owner = ledger.canonical := by
  simp [ownerPrice, Nat.ne_of_lt saved]

theorem newer_acceptance_expires_overlay (feed : Feed) (ledger : Ledger) (owner : Address)
    (floor timestamp price : Nat) (sync : feed.epoch = ledger.epoch)
    (newer : feed.timestamp < timestamp) :
    let after := (complete feed (install ledger owner floor ledger.epoch) true timestamp price).2
    after.epoch = ledger.epoch + 1 ∧
    (after.funding owner).epoch = ledger.epoch ∧
    ownerPrice after owner = conservative price feed.uncertainty := by
  simp only [complete, newer, and_self, ite_true, sync]
  refine ⟨trivial, ?_, ?_⟩
  · simp [install]
  · apply later_epoch_ignores_saved_floor
    simp [install]

theorem successful_growth_expires
    {feed : Feed} {ledger after : Ledger} {owner : Address} {reportId : ReportId}
    {demand total old commitment now baseFee : Nat}
    (growth : grow feed ledger owner reportId demand total old commitment now baseFee = some after)
    (later : Feed) (sync : later.epoch = ledger.epoch) (timestamp price : Nat)
    (newer : later.timestamp < timestamp) :
    let final := (complete later after true timestamp price).2
    (final.funding owner).epoch < final.epoch ∧
    ownerPrice final owner = conservative price later.uncertainty := by
  obtain ⟨_, epoch, result⟩ := growth_binds_report_and_epoch growth
  rw [result, epoch]
  obtain ⟨advanced, saved, selected⟩ := newer_acceptance_expires_overlay later ledger owner
    (reportFloor (feed.candidates reportId) feed.uncertainty) timestamp price sync newer
  exact ⟨by rw [saved, advanced]; exact Nat.lt_succ_self _, selected⟩

/-- A higher report floor can reject the same pledged withdrawal in the same epoch. -/
theorem floor_can_constrain :
    let unit := 10^18
    let reportId := 1
    let sponsor := 1
    let protocolFee := 1000
    let reporterFee := 2000
    let report : Candidate := ⟨sponsor, 1, true, 10, 100, 2 * unit, 396 * unit / 100⟩
    let feed : Feed := ⟨7, 581, 100000, 480, 780, unit, fun id =>
      if id = reportId then report else ⟨0, 0, false, 0, 0, 0, 0⟩⟩
    let ledger : Ledger := ⟨conservative (99 * unit / 100) feed.uncertainty, feed.epoch, fun _ => ⟨0, 0⟩⟩
    let old := 50 * unit
    let commitment := 100 * unit
    let positionRep := 230 * unit
    let pledged := 50 * unit
    let multiplier := 10500
    let health := 10000
    (feed.candidates reportId).reportedAt + feed.settlementTime < feed.timestamp ∧
    eligible feed (feed.candidates reportId) (postGrowthExposure old old old commitment) 582 10 ∧
    (protocolFee + reporterFee < feed.uncertainty ∧ feed.uncertainty < 10000000) ∧
    10500 ≤ multiplier ∧
    pledgedRepGuard ledger sponsor positionRep pledged commitment multiplier health ∧
    ∃ after, grow feed ledger sponsor reportId old old old commitment 582 10 = some after ∧
      after.epoch = feed.epoch ∧
      pledgedWithdrawalMinimum after sponsor commitment multiplier health ≤ positionRep ∧
      ¬pledgedRepGuard after sponsor positionRep pledged commitment multiplier health := by
  refine ⟨by decide, by decide, by decide, by decide, ?_, _, rfl, rfl, by decide, ?_⟩
  · unfold pledgedRepGuard
    decide
  · unfold pledgedRepGuard
    decide

end Inv30

#print axioms Inv30.batch_owner
#print axioms Inv30.direct_owner
#print axioms Inv30.growth_binds_report_and_epoch
#print axioms Inv30.installed_slot
#print axioms Inv30.installed_price
#print axioms Inv30.other_owner
#print axioms Inv30.sponsor_withdrawal
#print axioms Inv30.equal_time_preserves_epoch
#print axioms Inv30.equal_time_batch_growth_preserves_floor
#print axioms Inv30.later_epoch_ignores_saved_floor
#print axioms Inv30.newer_acceptance_expires_overlay
#print axioms Inv30.successful_growth_expires
#print axioms Inv30.floor_can_constrain
