import Inv30
import Proof
import LedgerLayout

namespace Inv30.WithdrawalRead

open Inv28.ObservationWrites

/-- The caller of a direct owner entry, or the sponsor installed by an
authenticated canonical feed dispatch before the ledger calls itself. -/
inductive Entry where
  | direct (sender : Address)
  | batch (sponsor : Address)

def Entry.owner (entry : Entry) (ledger : Address) : Address :=
  match entry with
  | .direct sender => capitalOwner ledger sender 0
  | .batch sponsor => capitalOwner ledger ledger sponsor

def Entry.ready (entry : Entry) : Prop :=
  match entry with
  | .direct _ => True
  | .batch sponsor => sponsor ≠ 0

/-- Symbolic address of the Solidity mapping entry, qualified by custody
contract. Offsets describe the relative words after the mapping hash. -/
def fundingLocation (ledger owner : Address) : Address × Address × Nat × Nat × Nat :=
  (ledger, owner, LedgerLayout.ownersRoot, LedgerLayout.floorOffset, LedgerLayout.epochOffset)

structure GrowthRun (ledgerAddress : Address) (entry : Entry)
    (feed : Feed) (before after : Ledger) (reportId : ReportId) : Prop where
  ready : entry.ready
  committed : ∃ demand total old commitment now baseFee,
    grow feed before (entry.owner ledgerAddress) reportId demand total old commitment now baseFee =
      some after

/-- Inputs at the actual pledged guard, after accounting, retirement serving
and owner settlement. The repayment operands come from this read, and may
differ from the original growth operands. -/
structure Withdrawal where
  amount : Nat
  free : Nat
  rep : Nat
  commitment : Nat
  multiplier : Nat
  health : Nat

def Withdrawal.pledged (w : Withdrawal) : Nat := w.amount - min w.amount w.free

def Withdrawal.reachesValuation (w : Withdrawal) : Prop :=
  w.pledged ≠ 0 ∧ w.pledged ≤ w.rep

def Withdrawal.minimum (w : Withdrawal) (ledger : Ledger) (entry : Entry)
    (address : Address) : Nat :=
  pledgedWithdrawalMinimum ledger (entry.owner address) w.commitment w.multiplier w.health

def Withdrawal.guard (w : Withdrawal) (ledger : Ledger) (entry : Entry)
    (address : Address) : Prop :=
  w.pledged ≤ w.rep ∧ w.minimum ledger entry address ≤ w.rep - w.pledged

/-- Frame only the price state read by this owner. Unrelated owners and the
owner's account, retirement, and earnings state may change. -/
def ReadFrame (before atRead : Ledger) (owner : Address) : Prop :=
  atRead.funding owner = before.funding owner ∧
  atRead.epoch = before.epoch ∧ atRead.canonical = before.canonical

theorem framed_owner_price {before atRead : Ledger} {owner : Address}
    (frame : ReadFrame before atRead owner) :
    ownerPrice atRead owner = ownerPrice before owner := by
  obtain ⟨slot, epoch, price⟩ := frame
  simp [ownerPrice, slot, epoch, price]

theorem growth_slot {address : Address} {entry : Entry} {feed : Feed}
    {before after : Ledger} {proofId : ReportId}
    (growth : GrowthRun address entry feed before after proofId) :
    let owner := entry.owner address
    let floor := reportFloor (feed.candidates proofId) feed.uncertainty
    (feed.candidates proofId).outcome = 1 ∧ after.epoch = feed.epoch ∧
    after.funding owner = ⟨max (ownerPrice before owner) floor, feed.epoch⟩ ∧
    ownerPrice after owner = max (ownerPrice before owner) floor := by
  obtain ⟨_, _, _, _, _, _, run⟩ := growth.committed
  obtain ⟨accepted, epoch, result⟩ := growth_binds_report_and_epoch run
  dsimp only
  rw [result, epoch, installed_slot, installed_price]
  exact ⟨accepted, rfl, rfl, rfl⟩

theorem withdrawal_reads_growth_slot
    {growthAddress withdrawalAddress : Address} {writer reader : Entry}
    {feed : Feed} {before after atRead : Ledger} {proofId : ReportId} {w : Withdrawal}
    (growth : GrowthRun growthAddress writer feed before after proofId)
    (sameLedger : withdrawalAddress = growthAddress)
    (sameOwner : reader.owner withdrawalAddress = writer.owner growthAddress)
    (frame : ReadFrame after atRead (writer.owner growthAddress))
    (_readerReady : reader.ready) (pledged : w.reachesValuation) :
    let owner := writer.owner growthAddress
    let floor := max (ownerPrice before owner) (reportFloor (feed.candidates proofId) feed.uncertainty)
    fundingLocation withdrawalAddress (reader.owner withdrawalAddress) =
        fundingLocation growthAddress owner ∧
    atRead.funding (reader.owner withdrawalAddress) = ⟨floor, atRead.epoch⟩ ∧
    w.minimum atRead reader withdrawalAddress =
      requiredRep w.commitment floor w.multiplier w.health ∧
    (w.guard atRead reader withdrawalAddress ↔
      requiredRep w.commitment floor w.multiplier w.health ≤ w.rep - w.pledged) := by
  obtain ⟨_, epoch, slot, price⟩ := growth_slot growth
  dsimp only
  subst withdrawalAddress
  rw [sameOwner]
  have minimum : w.minimum atRead reader growthAddress =
      requiredRep w.commitment
        (max (ownerPrice before (writer.owner growthAddress))
          (reportFloor (feed.candidates proofId) feed.uncertainty)) w.multiplier w.health := by
    unfold Withdrawal.minimum pledgedWithdrawalMinimum
    rw [sameOwner, framed_owner_price frame, price]
  refine ⟨rfl, ?_, minimum, ?_⟩
  · rw [frame.1, slot, frame.2.1, epoch]
  · simp [Withdrawal.guard, minimum, pledged.2]

/-- The selected calldata is projected after selector filtering and ABI decoding.
Other operations retain their positions in the batch. -/
inductive BatchOperation where
  | setCommitmentWithReport (commitment : Nat) (proofId : ReportId)
  | other
  deriving DecidableEq

/-- State omitted by the canonical observation trace, read from the same
source feed at completion. The canonical clock comes from replayed storage. -/
structure CompletionSource where
  blockTimestamp : Nat
  feedBefore : Feed
  batches : ReportId → List BatchOperation

def CompletionSource.feedAtDispatch (source : CompletionSource) (s : Storage)
    (events : List Event) : Feed :=
  let canonical := project slots (replay s events)
  { source.feedBefore with
    epoch := canonical.epoch
    timestamp := canonical.timestamp
    candidates := fun id =>
      let candidate := source.feedBefore.candidates id
      match operationsOf events with
      | some (batchId, _) => if id = batchId then { candidate with outcome := 1 } else candidate
      | none => candidate }

def CompletionSource.operationAt (source : CompletionSource) (events : List Event)
    (index : Nat) : Option BatchOperation := do
  let (batchId, _) ← operationsOf events
  (source.batches batchId)[index]?

/-- A successful growth at the selected operation index of an accepted
completion. The entry and operands come from the dispatch and its calldata. -/
structure DispatchedGrowth (source : CompletionSource) (s : Storage) (i : Input)
    (events : List Event) (address : Address) (before after : Ledger)
    (proofId : ReportId) : Prop where
  batchCandidate :
    let candidate := source.feedBefore.candidates i.reportId
    candidate.sponsor = i.sponsor ∧ candidate.outcome = i.outcome ∧
    candidate.amount1 = i.amount1 ∧ candidate.amount2 = i.amount2 ∧
    source.feedBefore.settlementTime = i.settlementTime ∧
    i.validated = some (candidate.reportedAt + i.settlementTime,
      candidate.amount2 * 10^18 / candidate.amount1)
  freshBatch : ∃ t p, i.validated = some (t, p) ∧ t ≠ 0 ∧
    source.blockTimestamp < t + source.feedBefore.validityWindow
  dispatch : operationsOf events = some (i.reportId, i.sponsor)
  ready : i.sponsor ≠ 0
  committed : ∃ index demand total old commitment,
    source.operationAt events index = some (.setCommitmentWithReport commitment proofId) ∧
    grow (source.feedAtDispatch s events) before ((Entry.batch i.sponsor).owner address)
      proofId demand total old commitment source.blockTimestamp i.baseFee = some after

theorem equal_time_batch_then_withdrawal
    {s : Storage} {i : Input} {timestamp price : Nat} {events : List Event}
    {address : Address} {reader : Entry} {source : CompletionSource} {before after atRead : Ledger}
    {proofId : ReportId} {w : Withdrawal}
    (validated : i.validated = some (timestamp, price))
    (equal : s slots.timestamp = timestamp) (completed : runAccepted s i = some events)
    (dispatched : DispatchedGrowth source s i events address before after proofId)
    (sameOwner : reader.owner address = i.sponsor)
    (frame : ReadFrame after atRead i.sponsor) (readerReady : reader.ready)
    (pledged : w.reachesValuation) :
    let feed := source.feedAtDispatch s events
    events = [.operations i.reportId i.sponsor] ∧ replay s events = s ∧
    atRead.epoch = s slots.epoch ∧
    fundingLocation address (reader.owner address) = fundingLocation address i.sponsor ∧
    atRead.funding i.sponsor =
      ⟨max (ownerPrice before i.sponsor) (reportFloor (feed.candidates proofId) feed.uncertainty),
        atRead.epoch⟩ ∧
    w.minimum atRead reader address = requiredRep w.commitment
      (max (ownerPrice before i.sponsor) (reportFloor (feed.candidates proofId) feed.uncertainty))
      w.multiplier w.health := by
  obtain ⟨event, unchanged, _⟩ := equal_time_frame s i timestamp price validated equal events completed
  obtain ⟨_, demand, total, old, commitment, _, run⟩ := dispatched.committed
  have growth : GrowthRun address (.batch i.sponsor) (source.feedAtDispatch s events)
      before after proofId :=
    ⟨dispatched.ready, demand, total, old, commitment, source.blockTimestamp, i.baseFee, run⟩
  have writer : (Entry.batch i.sponsor).owner address = i.sponsor := by
    simp [Entry.owner, capitalOwner, dispatched.ready]
  obtain ⟨location, slot, minimum, _⟩ := withdrawal_reads_growth_slot growth rfl
    (sameOwner.trans writer.symm) (by rwa [writer]) readerReady pledged
  obtain ⟨_, epoch, _, _⟩ := growth_slot growth
  have retainedEpoch : (source.feedAtDispatch s events).epoch = s slots.epoch := by
    simp [CompletionSource.feedAtDispatch, unchanged, project]
  exact ⟨event, unchanged, frame.2.1.trans (epoch.trans retainedEpoch),
    by simpa [writer] using location, by simpa [sameOwner, writer] using slot,
    by simpa [writer] using minimum⟩

/-- The authenticated ledger checkpoint stores the epoch and uncertainty the feed passes
to `acceptPrice` and leaves the per-owner mapping alone. -/
def acceptLedgerPrice (ledger : Ledger) (epoch rawPrice uncertainty : Nat) : Ledger :=
  { ledger with epoch := epoch, canonical := conservative rawPrice uncertainty }

theorem newer_checkpoint_then_withdrawal
    {s : Storage} {i : Input} {timestamp price : Nat} {events : List Event}
    {address : Address} {writer reader : Entry} {feed : Feed} {before after atRead : Ledger}
    {proofId : ReportId} {w : Withdrawal}
    (growth : GrowthRun address writer feed before after proofId)
    (sameOwner : reader.owner address = writer.owner address)
    (synchronized : s slots.epoch = after.epoch)
    (validated : i.validated = some (timestamp, price))
    (newer : s slots.timestamp < timestamp) (completed : runAccepted s i = some events)
    (feedUncertainty : i.uncertainty = feed.uncertainty)
    (afterCheckpoint : ∀ writes, events = writes ++
        [.checkpoint price (timestamp + window i) ((project slots (replay s writes)).epoch) i.uncertainty,
          .operations i.reportId i.sponsor] →
      ReadFrame (acceptLedgerPrice after
        ((project slots (replay s writes)).epoch) price i.uncertainty)
        atRead (writer.owner address))
    (_readerReady : reader.ready) (_pledged : w.reachesValuation) :
    fundingLocation address (reader.owner address) = fundingLocation address (writer.owner address) ∧
    atRead.funding (reader.owner address) = after.funding (writer.owner address) ∧
    atRead.epoch = after.epoch + 1 ∧
    (atRead.funding (reader.owner address)).epoch < atRead.epoch ∧
    w.minimum atRead reader address =
      requiredRep w.commitment (conservative price feed.uncertainty) w.multiplier w.health := by
  obtain ⟨writes, trace, prestate⟩ := checkpoint_prestate s i timestamp price validated newer events completed
  have frame := afterCheckpoint writes trace
  rw [prestate, synchronized, feedUncertainty] at frame
  obtain ⟨_, afterEpoch, slot, _⟩ := growth_slot growth
  have saved : atRead.funding (writer.owner address) = after.funding (writer.owner address) :=
    frame.1
  have epoch : atRead.epoch = after.epoch + 1 := frame.2.1
  have expired : (atRead.funding (writer.owner address)).epoch < atRead.epoch := by
    rw [saved, slot, epoch, afterEpoch]
    exact Nat.lt_succ_self _
  have selected := later_epoch_ignores_saved_floor atRead _ expired
  refine ⟨congrArg (fundingLocation address) sameOwner, ?_, epoch, ?_, ?_⟩
  · rwa [sameOwner]
  · rwa [sameOwner]
  · unfold Withdrawal.minimum pledgedWithdrawalMinimum
    rw [sameOwner, selected, frame.2.2]
    rfl

section DispatchChecks

private def fixtureInput : Input :=
  ⟨.callback 9, 1, 9, 7, 0, false, 10^18, 2, 0, 1, 1, 0, 10, 0, some (2, 2)⟩

private def fixtureStorage : Storage :=
  fun slot => if slot = slots.epoch then 7 else if slot = slots.timestamp then 2 else 1

private def fixtureEvents : List Event := [.operations 1 7]

private def fixtureFeed : Feed :=
  ⟨7, 2, 0, 1, 10, 0, fun id =>
    ⟨7, if id = 2 then 1 else 0, true, 10, 1, 10^18, id + 1⟩⟩

private def fixtureSource (operand : ReportId) : CompletionSource :=
  ⟨2, fixtureFeed, fun batch => if batch = 1 then [.setCommitmentWithReport (10^18) operand] else []⟩

private def fixtureLedger : Ledger := ⟨1, 7, fun _ => ⟨0, 0⟩⟩

private def fixtureAfter (floor : Nat) : Ledger := install fixtureLedger 7 floor 7

private def fixtureWithdrawal : Withdrawal := ⟨1, 0, 2, 10^18, 10000, 10000⟩

private theorem fixtureMinimum {proofId floor : Nat}
    (dispatched : DispatchedGrowth (fixtureSource proofId) fixtureStorage fixtureInput
      fixtureEvents 8 fixtureLedger (fixtureAfter floor) proofId) :
    fixtureWithdrawal.minimum (fixtureAfter floor) (.direct 7) 8 =
      requiredRep (10^18)
        (max 1 (reportFloor (((fixtureSource proofId).feedAtDispatch fixtureStorage fixtureEvents).candidates proofId) 0))
        10000 10000 := by
  obtain ⟨_, _, _, _, _, minimum⟩ := equal_time_batch_then_withdrawal
    (reader := .direct 7) (w := fixtureWithdrawal)
    rfl (by decide) (by decide) dispatched (direct_owner 8 7) ⟨rfl, rfl, rfl⟩ trivial
    (by unfold Withdrawal.reachesValuation; decide)
  exact minimum

-- The batch's own report is pending before completion and accepted at dispatch.
example : fixtureWithdrawal.minimum (fixtureAfter 2) (.direct 7) 8 = 2 := by
  exact fixtureMinimum (proofId := 1) ⟨⟨rfl, rfl, rfl, rfl, rfl, rfl⟩, ⟨2, 2, rfl, by decide, by decide⟩, rfl, by decide, 0, 0, 0, 0, 10^18, rfl, rfl⟩

-- A distinct, previously accepted report can be the calldata operand.
example : fixtureWithdrawal.minimum (fixtureAfter 3) (.direct 7) 8 = 3 := by
  exact fixtureMinimum (proofId := 2) ⟨⟨rfl, rfl, rfl, rfl, rfl, rfl⟩, ⟨2, 2, rfl, by decide, by decide⟩, rfl, by decide, 0, 0, 0, 0, 10^18, rfl, rfl⟩

-- The accepted report 2 cannot be substituted for an operation that names 1.
example : ¬ DispatchedGrowth (fixtureSource 1) fixtureStorage fixtureInput
    fixtureEvents 8 fixtureLedger (fixtureAfter 3) 2 := by
  intro dispatched
  obtain ⟨index, _, _, _, _, hit, _⟩ := dispatched.committed
  cases index <;> simp [CompletionSource.operationAt, fixtureEvents, operationsOf, fixtureSource] at hit

-- The batch and its calldata stay fixed while the batch game's REP amount changes.
private def differentGame : CompletionSource :=
  { fixtureSource 1 with feedBefore := { fixtureFeed with candidates := fun id =>
      if id = 1 then { fixtureFeed.candidates id with amount2 := 4 } else fixtureFeed.candidates id } }

example : ¬ DispatchedGrowth differentGame fixtureStorage fixtureInput
    fixtureEvents 8 fixtureLedger (fixtureAfter 4) 1 := by
  intro dispatched
  have wrong : (4 : Nat) = 2 := dispatched.batchCandidate.2.2.2.1
  contradiction

-- Only the decoded commitment changes. Even the smallest resulting exposure
-- requires more collateral than report 1 holds.
private def excessiveCommitment : CompletionSource :=
  { fixtureSource 1 with batches := fun batch =>
      if batch = 1 then [.setCommitmentWithReport (100 * 10^18 + 1) 1] else [] }

example : ¬ DispatchedGrowth excessiveCommitment fixtureStorage fixtureInput
    fixtureEvents 8 fixtureLedger (fixtureAfter 2) 1 := by
  intro dispatched
  obtain ⟨index, demand, total, old, commitment, hit, run⟩ := dispatched.committed
  cases index with
  | succ index => simp [CompletionSource.operationAt, excessiveCommitment, fixtureEvents, operationsOf] at hit
  | zero =>
    simp [CompletionSource.operationAt, excessiveCommitment, fixtureEvents, operationsOf] at hit
    subst commitment
    let feed := excessiveCommitment.feedAtDispatch fixtureStorage fixtureEvents
    have denied : ¬ eligible feed (feed.candidates 1)
        (postGrowthExposure demand total old (100 * 10^18 + 1)) excessiveCommitment.blockTimestamp fixtureInput.baseFee := by
      intro allowed
      have bound := allowed.2.2.2.2.2
      change 0 + ceilDiv (postGrowthExposure demand total old (100 * 10^18 + 1)) 100 ≤ 10^18 at bound
      unfold ceilDiv postGrowthExposure at bound
      omega
    change grow feed _ _ _ _ _ _ _ _ _ = _ at run
    simp [grow, reportAuthorization, denied] at run

private def unrelatedFeed : Feed :=
  { fixtureFeed with candidates := fun id => { fixtureFeed.candidates id with outcome := 1 } }

-- A same-sponsor, same-epoch feed authorizes 3, but the dispatch's feed does not.
example : GrowthRun 8 (.batch 7) unrelatedFeed fixtureLedger (fixtureAfter 4) 3 ∧
    ¬ DispatchedGrowth (fixtureSource 3) fixtureStorage fixtureInput
      fixtureEvents 8 fixtureLedger (fixtureAfter 4) 3 := by
  refine ⟨⟨by unfold Entry.ready; decide, 0, 0, 0, 10^18, 2, 1, rfl⟩, ?_⟩
  intro dispatched
  obtain ⟨_, demand, total, old, commitment, _, run⟩ := dispatched.committed
  have denied : reportAuthorization ((fixtureSource 3).feedAtDispatch fixtureStorage fixtureEvents)
      3 (postGrowthExposure demand total old commitment) (fixtureSource 3).blockTimestamp fixtureInput.baseFee = none := by
    have pending : (((fixtureSource 3).feedAtDispatch fixtureStorage fixtureEvents).candidates 3).outcome = 0 := rfl
    simp [reportAuthorization, eligible, pending]
  simp [grow, denied] at run

-- At block 12 the batch observation (timestamp 3) is fresh, while report
-- 2 (timestamp 2) has just expired. Block 11 still authorized its growth.
private def edgeSource : CompletionSource :=
  { fixtureSource 2 with blockTimestamp := 12, feedBefore := { fixtureFeed with
      candidates := fun id => if id = 1 then { fixtureFeed.candidates id with reportedAt := 2 }
        else fixtureFeed.candidates id } }

private def edgeInput : Input := { fixtureInput with validated := some (3, 2) }

private def edgeStorage : Storage := fun slot => if slot = slots.timestamp then 3 else fixtureStorage slot

example : runAccepted edgeStorage edgeInput = some fixtureEvents ∧
    edgeSource.blockTimestamp < 3 + edgeSource.feedBefore.validityWindow ∧
    grow (edgeSource.feedAtDispatch edgeStorage fixtureEvents) fixtureLedger 7 2
      0 0 0 (10^18) 11 edgeInput.baseFee = some (fixtureAfter 3) ∧
    ¬ DispatchedGrowth edgeSource edgeStorage edgeInput fixtureEvents 8 fixtureLedger
      (fixtureAfter 3) 2 := by
  refine ⟨by decide, by decide, rfl, ?_⟩
  intro dispatched
  obtain ⟨_, demand, total, old, commitment, _, run⟩ := dispatched.committed
  let feed := edgeSource.feedAtDispatch edgeStorage fixtureEvents
  have denied : ¬ eligible feed (feed.candidates 2)
      (postGrowthExposure demand total old commitment) edgeSource.blockTimestamp edgeInput.baseFee := by
    intro eligibleReport
    have impossible : 12 < 12 := eligibleReport.2.2.2.2.1
    omega
  change grow feed _ _ _ _ _ _ _ _ _ = _ at run
  simp [grow, reportAuthorization, denied] at run

end DispatchChecks

#print axioms withdrawal_reads_growth_slot
#print axioms equal_time_batch_then_withdrawal
#print axioms newer_checkpoint_then_withdrawal

end Inv30.WithdrawalRead
