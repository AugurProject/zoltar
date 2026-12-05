import CommittedAllocation
import Inv29

namespace Inv12.CommittedAllocation.Fixtures

open Inv09 (Leaf)
open PendingHistory
open Inv11
open ChildSlots (Request)
open ChoiceWrites (execute input)
open ExportInventory (ChoiceCall FreezeSlots Move)

open FreezeInventory (Index Roots)
open Journal (Lot Win Entry)
open FullAllocation (Liability unchosen weight)

private def parent : Request := ⟨0, 1⟩
private def source : Nat := 422220462229254117934944982286954034367995911245411786163654762557823765321

private def day : Nat := 24 * 60 * 60
private def reportConfig : Inv29.Config := ⟨480, 300⟩
private def parentReportAt : Nat := 100
private def parentSettlement := parentReportAt + reportConfig.challenge
private def parentCommitAt := parentSettlement + 1
private def parentMintAt := parentCommitAt + 1
private def parentFork := parentMintAt + 1
private def preparation := parentFork + 1
private def parentChoiceClose := SourceGuard.deadline parentFork
private def branchStart := parentChoiceClose + 1
private def closesAt := parentChoiceClose + 7 * day
private def opening := closesAt - day
private def submission := opening + 1
private def activation := closesAt
private def earliest := closesAt + 7 * day
private def sourceFork := earliest

private def auctionWindow (start opened bid finalized : Nat) : Prop :=
  parentChoiceClose ≤ start ∧ start < opened ∧ opened + day ≤ closesAt ∧
  opened < bid ∧ bid < closesAt ∧ closesAt ≤ finalized

theorem schedule :
    0 < parentFork ∧ parentFork ≤ preparation ∧ preparation < parentChoiceClose ∧
    auctionWindow branchStart opening submission activation ∧
    activation < earliest ∧ earliest ≤ sourceFork ∧ sourceFork < SourceGuard.deadline sourceFork ∧
    (∀ opened bid : Nat, ¬ auctionWindow activation opened bid activation) := by
  refine ⟨by decide, by decide, by decide, by unfold auctionWindow; decide, by decide, by decide, by decide, ?_⟩
  intro opened bid window
  obtain ⟨_, afterStart, fullDay, _, _, _⟩ := window
  change closesAt < opened at afterStart
  exact Nat.not_lt_of_ge (Nat.le_trans (Nat.le_add_right opened day) fullDay) afterStart

-- Local call operands carried alongside the coordinator's frame projection.
private structure AuctionOpening where
  child : Nat
  scope : Scope
  time : Nat
  close : Nat
  openedBefore : Bool
  forkTime : Nat
  lotCash : Nat
  targetLots : Nat
  inventory : Nat
  priceGrid : Nat
  floor : Nat

private def multiplier : Nat := 20000
private def bps : Nat := 10000
private def precision : Nat := 10^18
private def ceilDiv (n d : Nat) := (n + d - 1) / d

private def divider : Nat := 100
private def minimumReport : Nat := 1
private def errorPrecision : Nat := 10^7
private def uncertainty : Nat := 100000

-- The two undisputed reports use the same price and exposure arithmetic.
private structure Game where
  amount1 : Nat
  amount2 : Nat
  reportedAt : Nat
  reportCount : Nat

private structure Quote where
  feed : Nat
  conservativePrice : Nat
  settled : Nat
  validUntil : Nat
  cashLimit : Nat
  repLimit : Nat

private def settle (game : Game) (now : Nat) :=
  Inv29.step reportConfig (Inv29.requested game.reportedAt 0) (.settle now)

private def rawPrice (game : Game) := game.amount2 * precision / game.amount1

private def accept (game : Game) (now : Nat) (reportingOpen : Bool) (cash rep : Nat) :=
  Inv29.complete reportConfig (settle game now)
    ⟨now, reportingOpen, decide (game.reportCount = 2^24 - 1),
      decide (0 < game.reportCount ∧ minimumReport + ceilDiv cash divider ≤ game.amount1),
      decide (ceilDiv rep divider ≤ game.amount2),
      decide (0 < rawPrice game * errorPrecision / (errorPrecision + uncertainty)),
      false, false, false, false⟩

private def quoteOf (feed : Nat) (game : Game) (accepted : Inv29.State) : Quote :=
  ⟨feed, ceilDiv (rawPrice game * errorPrecision) (errorPrecision - uncertainty),
    accepted.canonicalAt, Inv29.canonicalExpiry reportConfig accepted,
    (game.amount1 - minimumReport) * divider, game.amount2 * divider⟩

private def parentGame : Game := ⟨100, 99, parentReportAt, 1⟩
-- The ready genesis pool has an empty capital index and settlement book at acceptance.
private def parentAccepted := accept parentGame parentSettlement (decide (parentSettlement < parentFork)) 0 0
private def parentQuote := quoteOf 104 parentGame parentAccepted
private def minimumLot : Nat := 2
private def parentCommitment := minimumLot
private def parentPledged : Nat := 4
private def parentHealthPrice := (parentPledged * bps / multiplier) * precision / parentCommitment
private def parentEligible :=
  if parentQuote.conservativePrice ≤ parentHealthPrice then parentCommitment else 0

-- One new-question purchase against the empty funded genesis book. The
-- trader pays the cash to settlement, with annual and minimum purchase fees zero.
private def parentDeposit : Nat := 2
private def parentTraderBalance : Nat := 2
private def parentTraderAllowance : Nat := 2
private def annualFeeBps : Nat := 0
private def minimumPurchaseFee : Nat := 0
private def parentPurchaseFee := max minimumPurchaseFee (ceilDiv
  (parentDeposit * annualFeeBps * day) (bps * 365 * day))
private def parentDemandBefore : Nat := 0
private def parentDemand := parentDemandBefore + parentDeposit
private def parentCapacity := parentEligible - parentDemandBefore
private def unitScale : Nat := 10^9
private def genesisUnits : Nat := 0
private def genesisCash : Nat := 0
private def parentMintShares := parentDeposit
private def parentCreditedUnits := parentDeposit * unitScale
private def parentUnits := genesisUnits + parentCreditedUnits
private def parentBookCash := genesisCash + parentDeposit

-- No fees or matured withdrawals change the live book before it is sealed.
-- The funded book's child target snapshots scaled cash over scaled units.
private def parentRequiredCash := ceilDiv parentUnits unitScale
private def targetCash := ceilDiv (ceilDiv (parentUnits * (parentBookCash * unitScale)) parentUnits) unitScale

-- Preparation does not import a position. No genesis owner chooses this
-- branch before start, and no child position is installed before closing.
private def chosenCommitment : Nat := 0
private def chosenBacking : Nat := 0
private def parentCash := parentBookCash * chosenCommitment / parentCommitment
private def shortfall := targetCash - parentCash
private def migrationInventory := parentPledged - chosenBacking
private def requestedLots := max 1 (shortfall / minimumLot)
private def coveringLot := max minimumLot (ceilDiv shortfall requestedLots)

private def opened : AuctionOpening :=
  ⟨source, ⟨101, 99, 102⟩, opening, closesAt, false, 0,
    coveringLot, ceilDiv shortfall coveringLot, migrationInventory, multiplier / Nat.gcd multiplier bps, 4⟩

private structure AuctionSubmission where
  auction : AuctionOpening
  time : Nat
  bid : FreezeInventory.Bid
  minimum : Nat
  fundedBalance : Nat

private def submitted : AuctionSubmission := ⟨opened, submission, ⟨1, 1, 1⟩, 4, 2⟩

private def scope := submitted.auction.scope
private def bid := submitted.bid
private def lotCash := opened.lotCash
private def inventory := opened.inventory
private def priceGrid := opened.priceGrid
private def floor := opened.floor
private def bidMinimum := submitted.minimum
private def targetLots := opened.targetLots

-- The child's reporting window begins after branch start. Until installation,
-- index totals and demand are zero, while the auction reserves the whole lot.
private def childIndexCommitment := chosenCommitment
private def childPledged := chosenBacking
private def childDemand : Nat := 0
private def auctionCommitment := chosenCommitment + targetLots * lotCash
private def oracleExposure := max (max childIndexCommitment auctionCommitment) childDemand
private def oracleRepExposure := inventory + childPledged

private def game : Game := ⟨100, 99, opening - reportConfig.challenge, 1⟩
private def pending := settle game opening
private def accepted :=
  accept game opening (decide (branchStart ≤ opening ∧ opening < closesAt)) oracleExposure oracleRepExposure
private def quote := quoteOf 103 game accepted

set_option maxRecDepth 8192 in
theorem reportWrites :
    branchStart ≤ game.reportedAt ∧ pending.settledAt = opening ∧ accepted.outcome = .accepted ∧
    0 < game.amount1 ∧ game.amount1 < 2^128 ∧ game.amount2 < 2^128 ∧
    oracleExposure = 2 ∧ oracleRepExposure = 4 ∧
    quote.settled = opening ∧ quote.validUntil = opening + 780 ∧
    quote.conservativePrice = precision ∧ quote.cashLimit = 9900 ∧ quote.repLimit = 9900 ∧
    (∀ n : Nat, n * divider ≠ oracleExposure ∧ n * divider ≠ oracleRepExposure) := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> try decide
  intro n
  change n * 100 ≠ 2 ∧ n * 100 ≠ 4
  omega

private def fundedQuote (q : Quote) (time : Nat) : Prop :=
  q.feed ≠ 0 ∧ q.settled ≠ 0 ∧ q.settled ≤ time ∧
  oracleExposure ≤ q.cashLimit ∧ inventory ≤ q.repLimit

private def bidDeposit := bid.requested * lotCash

-- Observed return from the cohort import during committed finalization.
private def installReturn : Nat := 1

-- The pinned _create preincrements both counters. Inserting in a
-- nonempty tree allocates one more node and leaves lastPositionId alone.
private def allocate (lastPositionId lastNode : Nat) : Nat × Nat :=
  (lastPositionId + 1, lastNode + 1)

private def cohortAllocation := allocate 0 0
private def retiredAllocation := allocate cohortAllocation.1 cohortAllocation.2
private def bidderAllocation := allocate retiredAllocation.1 (retiredAllocation.2 + 1)
private def thirdOwnerAllocation := allocate bidderAllocation.1 (bidderAllocation.2 + 2)
private def secondOwnerAllocation := allocate thirdOwnerAllocation.1 (thirdOwnerAllocation.2 + 2)

private def index : Index where
  nodes n offset := if offset = Inv09.Source.commitmentOffset then
    match n with | 4 => 2 | 1 => 2 | 10 => 8 | 7 => 4 | 9 => 6 | 2 => 2 | _ => 0
    else if n = 9 ∧ offset = Inv09.Source.leftOffset then 4
    else if n = 9 ∧ offset = Inv09.Source.rightOffset then 7
    else 0
  roots batch := match batch with | 0 => 1 | 2 => 9 | 3 => 10 | _ => 0
  currentBatch := 2
  nextBatch := 3
  positionId n := match n with | 1 => 1 | 2 => 2 | 4 => 3 | 7 => 4 | 10 => 5 | _ => 0
  positions id := match id with
    | 1 => ⟨1, scope.auction, 0⟩
    | 2 => ⟨2, 4, 2⟩
    | 3 => ⟨4, 1, 2⟩
    | 4 => ⟨7, 3, 2⟩
    | 5 => ⟨10, 2, 3⟩
    | _ => ⟨0, 0, 0⟩
  retired n := n == 2

private def storage (delivered : Bool) : ExportInventory.Storage where
  slot owner := if owner = 1 then 3 else if owner = 2 then 5 else if owner = 3 then 4 else if owner = 4 then 2 else 0
  node id := (index.positions id).node
  leaf n := ⟨if n = 4 then (if delivered then 7 else 3)
    else if n = 1 then (if delivered then 0 else 4) else if n = 2 then 8 else 5,
    if delivered ∧ n = 4 then 4
    else if delivered ∧ n = 1 then 0 else index.k n, index.retired n, false⟩
  batch id := (index.positions id).batch
  remaining n := if n = 4 then (if delivered then 2 else 0) else 0
  order id := if 2 ≤ id ∧ id ≤ 5 then id - 1 else 0
  currentBatch := index.currentBatch

private def roots : Roots index where
  active := some (.leaf (⟨1, 4, 2, 0⟩ : Leaf))
  current := some (.branch (.leaf ⟨4, 3, 2, 0⟩) (.leaf ⟨7, 5, 4, 0⟩))
  next := some (.leaf (⟨10, 5, 8, 0⟩ : Leaf))
  activeRead := by
    change FreezeInventory.Checked index 0 1 (.leaf ⟨1, 4, 2, 0⟩)
    refine .leaf (entry := ⟨1, 4, 2, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  currentRead := by
    change FreezeInventory.Checked index 2 9 (.branch (.leaf ⟨4, 3, 2, 0⟩) (.leaf ⟨7, 5, 4, 0⟩))
    refine .branch (leftId := 4) (rightId := 7) (by decide) rfl rfl rfl ?_ ?_
    · refine .leaf (entry := ⟨4, 3, 2, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
    · refine .leaf (entry := ⟨7, 5, 4, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  nextRead := by
    change FreezeInventory.Checked index 3 10 (.leaf ⟨10, 5, 8, 0⟩)
    refine .leaf (entry := ⟨10, 5, 8, 0⟩) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ <;> first | rfl | decide
  zeroWord := rfl
  distinctNodes := by decide

private def installed : FreezeInventory.Install := ⟨installReturn, scope.auction, lotCash, bid.requested, targetLots, [bid]⟩

private def lot : Lot := ⟨bid.id, bid.bidder, min targetLots bid.requested, lotCash⟩

private theorem cohort : FreezeInventory.CohortRead index (some installed) [lot] :=
  .installed (by decide) (by decide) (by decide) rfl rfl (by decide)
    (.install ⟨[], bid, [], rfl, by decide, by decide⟩ (by decide))

private theorem ownerSlots : FreezeSlots roots (FreezeInventory.installedId (some installed)) (storage false) where
  node := fun _ => rfl
  leaf := fun _ => ⟨rfl, rfl⟩
  backlink := by
    intro e mem nonspecial
    change e ∈ [⟨1, 4, 2, 0⟩, ⟨4, 3, 2, 0⟩, ⟨7, 5, 4, 0⟩, ⟨10, 5, 8, 0⟩] at mem
    simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
    rcases mem with rfl | rfl | rfl | rfl
    · exact (nonspecial rfl).elim
    · rfl
    · rfl
    · rfl
  reachable := by
    intro owner pos
    by_cases one : owner = 1
    · subst owner
      exact ⟨⟨4, 3, 2, 0⟩, by simp [Roots.entries, roots, FreezeInventory.leaves, Inv09.Tree.leaves], by decide, rfl, rfl⟩
    by_cases two : owner = 2
    · subst owner
      exact ⟨⟨10, 5, 8, 0⟩, by simp [Roots.entries, roots, FreezeInventory.leaves, Inv09.Tree.leaves], by decide, rfl, rfl⟩
    by_cases three : owner = 3
    · subst owner
      exact ⟨⟨7, 5, 4, 0⟩, by simp [Roots.entries, roots, FreezeInventory.leaves, Inv09.Tree.leaves], by decide, rfl, rfl⟩
    have zero : (storage false).k owner = 0 := by
      by_cases four : owner = 4
      · subst owner
        rfl
      · simp [ExportInventory.Storage.k, storage, one, two, three, four]
    omega

private def book : ClaimOrder.Snapshot := .bid .empty .empty ⟨bid.bidder, by decide⟩ bid.requested false 0 0
private def reads : Delivery.Reads :=
  ⟨[], fun owner => ⟨(storage false).slot owner, 0, 0⟩, installReturn, ClaimOrder.project targetLots book, fun _ => False, 0, 0, fun _ => 0⟩

private theorem oneLot : targetLots = 1 := by decide

private def win : Win where
  bid := bid.id
  reads := reads
  book := book
  receipt := ⟨[], 1, (ClaimOrder.removeFees (ClaimOrder.effective reads.order) []).1⟩
  after := ClaimOrder.winnerState reads.order []
  cut := targetLots
  bookRead := rfl
  backing := ⟨1, 4, 2, 4, 2, 3, 2, 0, 8, 25⟩
  position := fun id => (storage false).deliveryPosition id
  committed := .winner rfl (by simp [reads, Delivery.Reads.order]) (by decide)
  wellFormed := by
    simp [Inv22.WellFormed, Delivery.Reads.cohort, reads, book, ClaimOrder.project,
      ClaimOrder.rawWeight, ClaimOrder.accepted, Inv61.FeeInvariant, Inv61.weight,
      bid, submitted, oneLot, opened]
  lots := rfl
  rep := rfl
  commitment := rfl
  retirement := by unfold Delivery.retirementCovered; decide

private theorem delivery : Move (storage false) (storage true) win where
  slot := rfl
  leaf := rfl
  write := rfl
  frame := by
    intro owner other
    by_cases two : owner = 2
    · subst owner
      rfl
    by_cases three : owner = 3
    · subst owner
      rfl
    change owner ≠ 1 at other
    by_cases four : owner = 4
    · subst owner
      rfl
    simp [ExportInventory.Storage.k, storage, other, two, three, four]

private def call : ChoiceCall (storage true) where
  owner := 1
  outcome := 6
  adapter := scope.auction
  pending := 0
  frozen := true
  exported := false
  recorded := false
  claimCommitment := 4
  settledSlot := 3
  returned := ⟨7, 4, 1, 2, 2⟩
  frozenOk := rfl
  freshExport := rfl
  pendingOk := rfl
  ordinaryOwner := by decide
  freshChoice := rfl
  claimRead := fun _ => rfl
  settledRead := rfl
  payloadRead := rfl
  coordinatorRep := by decide
  importCommitment := by decide

private def prior : List JournalKeys.Occurrence :=
  [.slot .other, .slot .other, .slot .other,
    .slot (.prepare parent), .slot (.prepare parent), .slot .other, .slot .other, .slot .other]

private def clearing : Clearing scope where
  fill id := if id = bid.id then lot.filled else 0
  piece id := if id = bid.id then some lot.piece else none

private def submit (s : Storage scope) (id bidder : Nat) : Storage scope :=
  ⟨id, update s.bidder id (some bidder), update s.counter bidder (s.counter bidder + 1), s.claimed⟩

private def claim (s : Storage scope) (id bidder : Nat) : Storage scope :=
  { s with counter := update s.counter bidder (s.counter bidder - 1), claimed := update s.claimed id true }

private def registered := submit (initial scope) bid.id bid.bidder
private def afterWin := claim registered bid.id bid.bidder
private def catalogue : List (Nat × Nat) := [(bid.id, bid.bidder)]

private theorem registration : Registration (initial scope) registered bid.id bid.bidder :=
  ⟨by decide, rfl, rfl, by decide, by decide, rfl, rfl, rfl, rfl⟩

theorem auctionRegistration :
    submitted.auction = opened ∧
    0 < lot.filled ∧ lot.filled ≤ bid.requested ∧
    installed.adapter = scope.auction ∧ installed.book = [bid] ∧
    clearing.fill bid.id = lot.filled ∧ clearing.piece bid.id = some lot.piece ∧
    Registration (initial scope) registered bid.id bid.bidder := by
  exact ⟨rfl, by decide, by decide, rfl, rfl, rfl, rfl, registration⟩

private theorem registeredHistory : History clearing registered catalogue [] :=
  .register .start registration

private def cut : Cut where
  source := source
  forkTime := sourceFork
  time := sourceFork + 1
  index := index
  roots := roots
  installed := some installed
  lots := [lot]
  cohort := cohort
  reads := ⟨16, 5, 5, 16, rfl, rfl, rfl⟩
  otherSeals := fun _ => ⟨0, 0, 0, 0⟩
  bidAt := fun path => if path.isEmpty then some bid.id else none

private def start : State scope :=
  ⟨storage false, registered, catalogue, [], ChoiceWrites.initial, [], cut.inventory.inventory.pieces, []⟩

private theorem atCut : AtCut cut clearing prior start where
  ownerSlots := ownerSlots
  pendingHistory := registeredHistory
  coordinatorHistory := .frame (.frame (.frame (.frame (.frame (.frame (.frame (.frame .start _ trivial) _ trivial) _ trivial) _ trivial) _ trivial) _ trivial) _ trivial) _ trivial
  noSourceRequest := by
    intro event member request found
    change event ∈ [ChildSlots.Event.other, .other, .other, .prepare parent, .prepare parent, .other, .other, .other] at member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    all_goals first | contradiction | (have eq := Option.some.inj found; subst request; decide)
  emptyChosen := rfl
  allPieces := rfl
  emptyDelivered := rfl
  preFreezeWins := by simp [start]
  forkExists := by decide
  forkBeforeFreeze := by decide

private def ready : State scope := { start with
  ledger := storage true
  pending := afterWin
  wins := [win]
  delivered := [1] }

private def chooseTwo : ChoiceCall (storage true) :=
  { call with
    owner := 2
    claimCommitment := 8
    settledSlot := 5
    returned := ⟨5, 8, 2, 0, 4⟩
    ordinaryOwner := by decide
    claimRead := fun _ => rfl
    settledRead := rfl
    payloadRead := rfl
    coordinatorRep := by decide
    importCommitment := by decide }

private def chooseThree : ChoiceCall (storage true) :=
  { call with
    owner := 3
    outcome := 7
    claimCommitment := 4
    settledSlot := 4
    returned := ⟨5, 4, 1, 0, 3⟩
    ordinaryOwner := by decide
    claimRead := fun _ => rfl
    settledRead := rfl
    payloadRead := rfl
    coordinatorRep := by decide
    importCommitment := by decide }

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem keyA : ChildSlots.nativeKey ⟨source, 6⟩ =
    439890403334626593680959248503534780491405226310252005371418152623251364344 := by decide +kernel

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem keyB : ChildSlots.nativeKey ⟨source, 7⟩ =
    236207098571287406495086762816199777644482892679633791094827339429909415264 := by decide +kernel

private def receipt (i : ChoiceWrites.Input) : ChoiceWrites.Import := fun _ args =>
  decide (args = ⟨i.child, i.owner, i.position, i.target⟩ ∧ 10000 ≤ args.target ∧
    args.position.remaining < args.position.commitment ∧
    (args.position.batch ≠ 0 ∨ args.position.remaining = 0))

private theorem inputOne :
    input call cut.source 10000 cut.seals =
      ⟨source, 6, 1, ChildSlots.nativeKey ⟨source, 6⟩, ⟨7, 4, 1, 2, 2⟩, 10000, 5, 16⟩ := rfl

private theorem inputTwo :
    input chooseTwo cut.source 10000 cut.seals =
      ⟨source, 6, 2, ChildSlots.nativeKey ⟨source, 6⟩, ⟨5, 8, 2, 0, 4⟩, 10000, 5, 16⟩ := rfl

private theorem inputThree :
    input chooseThree cut.source 10000 cut.seals =
      ⟨source, 7, 3, ChildSlots.nativeKey ⟨source, 7⟩, ⟨5, 4, 1, 0, 3⟩, 10000, 5, 16⟩ := rfl

private def afterChoice (s : State scope) (call : ChoiceCall s.ledger) (backing chosen gross assigned : Nat) :
    State scope :=
  let i := input call cut.source 10000 cut.seals
  let backingWritten := s.coordinator.setBacking i.child backing
  let chosenWritten := backingWritten.setCommitment i.child chosen
  let grossWritten := chosenWritten.setParentCash i.child gross
  let assignedWritten := grossWritten.setAssignedCash i.source assigned
  { s with
    coordinator := assignedWritten.record i
    chosen := call.owner :: s.chosen
    pieces := unchosen call.owner s.pieces }

private def one := afterChoice ready call 7 4 1 1
private def two := afterChoice one chooseTwo 12 12 3 3
private def three := afterChoice two chooseThree 5 4 1 4

private theorem winRead : PendingHistory.WinningRead clearing win 1 1 1 :=
  ⟨rfl, rfl, rfl, by decide, rfl, rfl⟩

private theorem ownerOnePiece : ∀ p ∈ ready.pieces, p.owner = call.owner → ∀ id, p.bid = some id →
    ready.pending.bidder id = some p.owner ∧ clearing.piece id = some p ∧ 0 < clearing.fill id := by
  intro p mem same id bid
  change p ∈ [lot.piece, ⟨1, 2, none⟩, ⟨3, 4, none⟩, ⟨2, 8, none⟩] at mem
  simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
  rcases mem with rfl | rfl | rfl | rfl
  · have eq : id = 1 := (Option.some.inj bid).symm
    subst id
    exact ⟨rfl, rfl, by decide⟩
  · contradiction
  · contradiction
  · contradiction

private theorem afterOneNoBids (p : Liability) (mem : p ∈ one.pieces) : p.bid = none := by
  change p ∈ [⟨3, 4, none⟩, ⟨2, 8, none⟩] at mem
  simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
  rcases mem with rfl | rfl <;> rfl

private def sharedEntries : List Entry :=
  [⟨cut.time, .frame⟩, ⟨cut.time + 1, .materialize win⟩,
    ⟨cut.time + 2, .choose call.read⟩, ⟨cut.time + 3, .choose chooseTwo.read⟩]

private def lastEntry : Entry := ⟨cut.time + 4, .choose chooseThree.read⟩
private def revertedRecovery : FirstFunding.Recovery := ⟨SourceGuard.deadline sourceFork, 10, 11, 1⟩
private def revertedEntry : Entry := ⟨revertedRecovery.time, .frame⟩
private def recovery : FirstFunding.Recovery := { revertedRecovery with time := revertedRecovery.time + 1 }
private def fullEntries := sharedEntries ++ [lastEntry, revertedEntry]
private def partialEntries := sharedEntries ++ [revertedEntry]

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem suffix {rest : List Entry} {last : State scope}
    (tail : Stream cut clearing two rest last) :
    Stream cut clearing start (sharedEntries ++ rest) last := by
  refine Stream.frame _ trivial ?_
  apply Stream.move (pending := afterWin) win
    ⟨⟨rfl, by decide⟩, rfl, by decide, rfl, rfl, rfl, rfl⟩ winRead delivery
    (by simp [start]) List.mem_cons_self (by simp [start]) rfl
  refine Stream.choose (s := ready) (ledger := storage true) (coordinator := one.coordinator) call rfl ownerOnePiece
    (by decide) (fun _ _ => rfl) rfl
    (accept := receipt (input call cut.source 10000 cut.seals)) (target := 10000) ?_ (by unfold SourceGuard.choose; decide) ?_
  · simp only [one, afterChoice, inputOne, keyA]
    rfl
  refine Stream.choose (s := one) (ledger := storage true) (coordinator := two.coordinator) chooseTwo rfl
    (fun p mem _ _ bid => by rw [afterOneNoBids p mem] at bid; contradiction)
    (by decide) (fun _ _ => rfl) (by decide)
    (accept := receipt (input chooseTwo cut.source 10000 cut.seals)) (target := 10000) ?_ (by unfold SourceGuard.choose; decide) ?_
  · simp only [two, one, afterChoice, inputOne, inputTwo, keyA]
    rfl
  exact tail

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem fullStream : Stream cut clearing start fullEntries three := by
  apply suffix
  refine Stream.choose (s := two) (ledger := storage true) (coordinator := three.coordinator) chooseThree rfl
    (fun p mem _ _ bid => by
      have prior : p ∈ one.pieces := (List.mem_filter.mp mem).1
      rw [afterOneNoBids p prior] at bid
      contradiction)
    (by decide) (fun _ _ => rfl) (by decide)
    (accept := receipt (input chooseThree cut.source 10000 cut.seals)) (target := 10000) ?_ (by unfold SourceGuard.choose; decide) ?_
  · simp only [three, two, one, afterChoice, inputOne, inputTwo, inputThree, keyA, keyB]
    rfl
  exact .frame revertedEntry trivial (.done _)

private theorem covers : FullAllocation.Covers cut.inventory.inventory.pieces (Journal.records fullEntries) := by
  intro p mem
  change p ∈ [lot.piece, ⟨1, 2, none⟩, ⟨3, 4, none⟩, ⟨2, 8, none⟩] at mem
  simp only [List.mem_cons, List.not_mem_nil, or_false] at mem
  rcases mem with rfl | rfl | rfl | rfl <;> decide

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem sharedFold : sourceState cut partialEntries =
    Choices.run 5 16 [⟨ChildSlots.nativeKey ⟨source, 6⟩, 7, 4⟩,
      ⟨ChildSlots.nativeKey ⟨source, 6⟩, 5, 8⟩] := rfl

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem fullFold : sourceState cut fullEntries =
    Choices.run 5 16 [⟨ChildSlots.nativeKey ⟨source, 6⟩, 7, 4⟩,
      ⟨ChildSlots.nativeKey ⟨source, 6⟩, 5, 8⟩, ⟨ChildSlots.nativeKey ⟨source, 7⟩, 5, 4⟩] := rfl

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private theorem parentKey : ChildSlots.nativeKey parent = source := by decide +kernel

private theorem sharedKeys : JournalKeys.check ChildSlots.nativeKey (prior ++ slots cut partialEntries) = true := by
  change (let rows := [(ChildSlots.nativeKey parent, 0), (ChildSlots.nativeKey parent, 0),
    (ChildSlots.nativeKey ⟨source, 6⟩, source),
    (ChildSlots.nativeKey ⟨source, 6⟩, source)]
    rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2) = true
  rw [parentKey, keyA]
  decide

private theorem fullKeys : JournalKeys.check ChildSlots.nativeKey (prior ++ slots cut fullEntries) = true := by
  change (let rows := [(ChildSlots.nativeKey parent, 0), (ChildSlots.nativeKey parent, 0),
    (ChildSlots.nativeKey ⟨source, 6⟩, source),
    (ChildSlots.nativeKey ⟨source, 6⟩, source), (ChildSlots.nativeKey ⟨source, 7⟩, source)]
    rows.all fun a => rows.all fun b => a.1 != b.1 || a.2 == b.2) = true
  rw [parentKey, keyA, keyB]
  decide

private def observe (call : FirstFunding.Call) : FirstFunding.Attempt := ⟨call, true, true⟩

private def settleParent := observe (.frame parentSettlement)
private def commitParent := observe (.frame parentCommitAt)
private def mintParent := observe (.frame parentMintAt)
private def parentAttempts := [settleParent, commitParent, mintParent]

private def prepareParent := observe (.prepare preparation parent)
private def startParent := observe (.startBranch branchStart parent)
-- Opening and submission affect the source auction and ledger, and frame
-- the coordinator words tracked by FirstFunding.
private def openAuction := observe (.frame opened.time)
private def submitBid := observe (.frame submitted.time)
private def finalizeParent := observe (.frame activation)

private def auctionAttempts := [prepareParent, startParent, openAuction, submitBid, finalizeParent]

private def commonAttempts : List FirstFunding.Attempt :=
  parentAttempts ++ auctionAttempts ++ [
    observe (.sourceFreeze cut.time false), observe (.frame (cut.time + 1)),
    observe (.choose source (cut.time + 2) call.read.record),
    observe (.choose source (cut.time + 3) chooseTwo.read.record)]

private def reverted : FirstFunding.Attempt := ⟨.recover source revertedRecovery, true, false⟩

private def beforeEarlier (full : Bool) : List FirstFunding.Attempt :=
  commonAttempts ++ (if full then [observe (.choose source lastEntry.time chooseThree.read.record)] else [])

private def attempts (full : Bool) : List FirstFunding.Attempt := beforeEarlier full ++ [reverted]

private def terminal : FirstFunding.Attempt := observe (.recover source recovery)

private def fixtureEntries (full : Bool) : List Entry := if full then fullEntries else partialEntries

private def trace (full : Bool) := cut.trace prior (fixtureEntries full) recovery

/-- The modeled finalization commits the fresh allocator's first return.
The same prefix, storage slots and materialization feed both choice histories. -/
theorem installedPosition (full : Bool) :
    finalizeParent ∈ attempts full ∧ finalizeParent.tailCommitted = true ∧
    installReturn = cohortAllocation.1 ∧ installReturn = 1 ∧
    FreezeInventory.installedId cut.installed = installReturn ∧
    (index.positions installReturn).owner = scope.auction ∧
    (index.positions installReturn).batch = 0 ∧
    (index.positions installReturn).node = cohortAllocation.2 ∧
    index.positionId cohortAllocation.2 = installReturn ∧
    index.roots 0 = cohortAllocation.2 ∧
    (storage false).node installReturn = cohortAllocation.2 ∧
    win.reads.cohortId = installReturn ∧
    win.backing.cohortRep = ((storage false).deliveryPosition installReturn).rep ∧
    win.backing.cohortCommitment = ((storage false).deliveryPosition installReturn).commitment ∧
    ((storage true).deliveryPosition installReturn).commitment = 0 ∧
    (∀ row ∈ [(4, retiredAllocation), (1, bidderAllocation),
        (3, thirdOwnerAllocation), (2, secondOwnerAllocation)],
      (storage false).slot row.1 = row.2.1 ∧ (storage true).slot row.1 = row.2.1 ∧
      (index.positions row.2.1).owner = row.1 ∧
      (index.positions row.2.1).node = row.2.2 ∧ index.positionId row.2.2 = row.2.1) ∧
    (win.reads.accounts bid.bidder).positionId = bidderAllocation.1 ∧
    call.settledSlot = bidderAllocation.1 ∧ chooseTwo.settledSlot = secondOwnerAllocation.1 ∧
    chooseThree.settledSlot = thirdOwnerAllocation.1 ∧
    sharedEntries[1]? = some ⟨cut.time + 1, .materialize win⟩ ∧
    sharedEntries[2]? = some ⟨cut.time + 2, .choose call.read⟩ ∧
    sharedEntries[3]? = some ⟨cut.time + 3, .choose chooseTwo.read⟩ ∧
    lastEntry.action = .choose chooseThree.read ∧
    (fixtureEntries full).take sharedEntries.length = sharedEntries ∧
    (if full then fixtureEntries full = sharedEntries ++ [lastEntry, revertedEntry]
      else fixtureEntries full = sharedEntries ++ [revertedEntry]) := by
  refine ⟨?_,
    -- Return, cut, index and cohort delivery reads.
    rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl,
    -- Owner slots, settled slots and the entries that consume them.
    ?_, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, ?_, ?_⟩
  · cases full <;> simp [attempts, beforeEarlier, commonAttempts, auctionAttempts]
  · intro row member
    simp only [List.mem_cons, List.not_mem_nil, or_false] at member
    rcases member with rfl | rfl | rfl | rfl <;> exact ⟨rfl, rfl, rfl, rfl, rfl⟩
  · cases full <;> rfl
  · cases full <;> exact rfl

theorem parentFunding (full : Bool) :
    (attempts full).take 3 = parentAttempts ∧
    (parentAttempts.map fun a => (a.prefixOK, a.tailCommitted)) = List.replicate 3 (true, true) ∧
    parent.source = 0 ∧
    0 < parentGame.reportedAt ∧ parentGame.reportedAt + reportConfig.challenge = parentSettlement ∧
    (settle parentGame parentSettlement).settledAt = parentSettlement ∧
    parentAccepted.outcome = .accepted ∧ parentQuote.settled = parentSettlement ∧
    parentSettlement < parentCommitAt ∧ parentCommitAt < parentMintAt ∧ parentMintAt < parentFork ∧
    parentMintAt < parentQuote.validUntil ∧ parentQuote.conservativePrice = precision ∧
    parentQuote.validUntil < 2^48 ∧
    0 < parentGame.amount1 ∧ parentGame.amount1 < 2^128 ∧ parentGame.amount2 < 2^128 ∧
    minimumLot ≤ parentCommitment ∧ parentCommitment ≤ parentQuote.cashLimit ∧
    parentPledged ≤ parentQuote.repLimit ∧ parentQuote.conservativePrice ≤ parentHealthPrice ∧
    genesisUnits = 0 ∧ ceilDiv genesisUnits unitScale ≤ genesisCash ∧
    0 < parentDeposit ∧ parentPurchaseFee = 0 ∧
    parentDeposit + parentPurchaseFee ≤ parentTraderBalance ∧
    parentDeposit + parentPurchaseFee ≤ parentTraderAllowance ∧
    parentDeposit ≤ parentCapacity ∧ parentDemand ≤ parentEligible ∧
    0 < parentMintShares ∧ parentMintShares = parentDeposit ∧
    parentBookCash < 2^128 ∧ parentUnits < 2^128 ∧
    parentUnits = 2 * unitScale ∧ parentRequiredCash ≤ parentBookCash ∧
    targetCash = parentBookCash ∧ parentCash = 0 ∧ shortfall = 2 ∧
    prepareParent.call.time = preparation ∧ startParent.call.time = branchStart ∧
    parentFork ≤ preparation ∧ preparation < parentChoiceClose ∧ parentChoiceClose ≤ branchStart := by
  refine ⟨?_, ?_⟩
  · cases full <;> rfl
  · decide

theorem parentFinalization (full : Bool) :
    let t := trace full
    let beforeStart := (FirstFunding.run t ChildSlots.nativeKey FirstFunding.constructed (parentAttempts ++ [prepareParent])).1
    let beforeFinalize := (FirstFunding.run t ChildSlots.nativeKey FirstFunding.constructed
      (parentAttempts ++ [prepareParent, startParent, openAuction, submitBid])).1
    let startedOrReady := startParent.prefixOK && startParent.tailCommitted
    beforeStart.slots.preparedBy source = some parent ∧
    beforeFinalize.slots.preparedBy source = some parent ∧
    startParent.call = .startBranch branchStart parent ∧
    startedOrReady = true ∧
    FirstFunding.finalizeAttempt t beforeFinalize source activation startedOrReady true = finalizeParent := by
  have foreign : parent.source ≠ (trace full).source := by
    change 0 ≠ source
    decide
  dsimp only
  simp [FirstFunding.run, FirstFunding.finalizeAttempt, FirstFunding.step, FirstFunding.applyCall,
    FirstFunding.prepareWorld, prepareParent, startParent, openAuction, submitBid, finalizeParent,
    parentAttempts, settleParent, commitParent, mintParent,
    observe, foreign, FirstFunding.constructed, ChildSlots.step, ChildSlots.prepare,
    ChildSlots.initial, ChildSlots.write, parentKey]

theorem auctionGuards (full : Bool) :
    (attempts full).take 8 = parentAttempts ++ auctionAttempts ∧
    (auctionAttempts.map fun a => (a.prefixOK, a.tailCommitted)) = List.replicate 5 (true, true) ∧
    auctionWindow startParent.call.time openAuction.call.time submitBid.call.time finalizeParent.call.time ∧
    opened.child = source ∧ opened.close = closesAt ∧ opened.openedBefore = false ∧ opened.forkTime = 0 ∧
    opened.time < sourceFork ∧ submitted.time < sourceFork ∧ closesAt < sourceFork ∧
    0 < parentUnits ∧ parentCash ≤ targetCash ∧ minimumLot ≤ shortfall ∧
    inventory = parentPledged - chosenBacking ∧ lotCash = shortfall ∧
    10500 ≤ multiplier ∧ priceGrid = multiplier / Nat.gcd multiplier bps ∧
    0 < quote.conservativePrice ∧
    (let base := ceilDiv (lotCash * quote.conservativePrice) precision
     let required := ceilDiv (ceilDiv (base * multiplier) bps * bps) bps
     floor = ceilDiv required priceGrid * priceGrid) ∧
    win.backing.repPerLot = max bidMinimum floor ∧
    win.backing.repPerLot * bps % multiplier = 0 ∧
    installed.rate = lotCash ∧ win.backing.commitmentPerLot = installed.rate ∧
    targetLots = 1 ∧ 0 < closesAt ∧
    0 < targetLots ∧ 0 < lotCash ∧ 0 < inventory ∧ floor ≤ inventory ∧
    targetLots * lotCash < 2^128 ∧ inventory ≤ 11000000 * 10^18 ∧
    fundedQuote quote opened.time ∧ opened.time < quote.validUntil ∧
    fundedQuote quote closesAt ∧ closesAt - quote.settled ≤ day ∧
    0 < bid.requested ∧ bidDeposit < 2^128 ∧ bidDeposit ≤ submitted.fundedBalance ∧
    0 < bidMinimum ∧ floor ≤ bidMinimum ∧ bidMinimum % priceGrid = 0 ∧
    bidMinimum ≤ inventory - inventory % priceGrid ∧ 0 < min targetLots (inventory / bidMinimum) := by
  refine ⟨?_, rfl, ?_⟩
  · cases full <;> rfl
  · unfold auctionWindow fundedQuote
    decide

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
private def history (full : Bool) : RecoveryHistory (trace full) recovery where
  calls := attempts full
  terminal := terminal
  aligned := by cases full <;> exact ⟨rfl, rfl⟩
  ordered := by cases full <;> decide
  noEarlier := by
    cases full <;> repeat first
      | apply FirstFunding.NoRecovery.nil
      | refine FirstFunding.NoRecovery.cons (by
          rintro ⟨_, callEq, _, kept, _⟩
          first | (cases kept; done) | cases callEq) ?_
  call := rfl
  commit := by
    refine ⟨recovery, rfl, rfl, rfl, Or.inl ?_, by change SourceGuard.deadline sourceFork ≤ _; decide, Or.inr ?_⟩
    · cases full <;> rfl
    · cases full <;> decide +kernel
  atFreeze := by cases full <;> rfl

private theorem last_excluded {t : Journal.Trace} {w : FirstFunding.World}
    {calls : List FirstFunding.Attempt} {a : FirstFunding.Attempt}
    (noEarlier : FirstFunding.NoRecovery t ChildSlots.nativeKey w (calls ++ [a])) :
    ¬ FirstFunding.committedRecovery t (FirstFunding.run t ChildSlots.nativeKey w calls).1 a := by
  induction calls generalizing w with
  | nil => cases noEarlier with | cons excluded _ => exact excluded
  | cons head rest ih => cases noEarlier with | cons _ tail => exact ih tail

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem earlierCommitDisqualifies (full : Bool) :
    ¬ FirstFunding.NoRecovery (trace full) ChildSlots.nativeKey FirstFunding.constructed
      (beforeEarlier full ++ [{ reverted with tailCommitted := true }]) := by
  intro noEarlier
  apply last_excluded noEarlier
  refine ⟨revertedRecovery, rfl, rfl, rfl, Or.inl ?_, by change SourceGuard.deadline sourceFork ≤ _; decide, Or.inr ?_⟩
  · cases full <;> rfl
  · cases full <;> decide +kernel

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem fullAllocation :
    let entries := fullEntries
    let state := sourceState cut entries
    let funded := (history true).after
    state.children.length = 2 ∧ state.children.Nodup ∧
    three.coordinator.assignedCash cut.source = 4 ∧
    RecoveryBoundary.exported (Journal.records entries) = 16 ∧ weight three.pieces = 0 ∧
    funded.neutral = 1 ∧ funded.neutral ≤ state.children.length - 1 := by
  dsimp only
  have count : (sourceState cut fullEntries).children.length = 2 := by rw [fullFold, keyA, keyB]; decide
  obtain ⟨_, _, _, _, _, _, _, distinct, _, _, _, sum, _, neutral, _, coverage, dust⟩ :=
    firstRecovery (r := recovery) ⟨atCut, fullStream, by decide⟩ (history true) fullKeys
  have assigned : three.coordinator.assignedCash cut.source = 4 :=
    sum.trans (by rw [fullFold, keyA, keyB]; decide)
  have exported := coverage covers
  have bound := dust exported (by omega)
  exact ⟨count, distinct, assigned, exported, rfl, neutral.trans (congrArg (5 - ·) assigned), bound⟩

private theorem partialStream : Stream cut clearing start partialEntries two := by
  exact suffix (.frame revertedEntry trivial (.done two))

set_option maxRecDepth 8192 in
set_option maxHeartbeats 8000000 in
theorem partialAllocation :
    let state := sourceState cut partialEntries
    let funded := (history false).after
    state.children.length = 1 ∧ state.children.Nodup ∧
    two.coordinator.assignedCash cut.source = 3 ∧
    RecoveryBoundary.exported (Journal.records partialEntries) = 12 ∧ weight two.pieces = 4 ∧
    funded.neutral = 2 ∧
    16 * funded.neutral = 5 * weight two.pieces + (state.children.map (fun k => 5 * state.chosen k % 16)).sum := by
  dsimp only
  obtain ⟨_, _, _, _, _, _, _, distinct, _, _, _, sum, _, neutral, residual, _, _⟩ :=
    firstRecovery (r := recovery) ⟨atCut, partialStream, by decide⟩ (history false) sharedKeys
  have assigned : two.coordinator.assignedCash cut.source = 3 := sum.trans (by rw [sharedFold, keyA]; decide)
  exact ⟨by rw [sharedFold, keyA]; decide, distinct, assigned, rfl, rfl,
    neutral.trans (congrArg (5 - ·) assigned), residual (by decide)⟩

#print axioms installedPosition
#print axioms schedule
#print axioms parentFunding
#print axioms parentFinalization
#print axioms reportWrites
#print axioms auctionGuards
#print axioms auctionRegistration
#print axioms earlierCommitDisqualifies
#print axioms fullAllocation
#print axioms partialAllocation

end Inv12.CommittedAllocation.Fixtures
