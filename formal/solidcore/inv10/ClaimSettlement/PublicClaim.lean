import ClaimHistory

namespace Inv10.ClaimSettlement
open Comparison CommittedClaim

structure Penalty where
  started : Nat
  amount : Nat
  deriving DecidableEq

structure State where
  context : Context
  index : Nat → Leaf
  penalties : Nat → Penalty
  claimed : Nat → Bool
  unclaimed : Nat → Nat

-- Position lookup and the two independent ID-keyed penalty fields.
def indexedLeaf (s : State) (id : Nat) : Leaf :=
  let leaf := s.index id
  let penalty := s.penalties id
  { leaf with clock := { leaf.clock with penaltyTime := penalty.started, paid := penalty.amount } }

def context (s : State) : Context :=
  { s.context with
    cohort := indexedLeaf s s.context.cohortId
    owners := fun bidder =>
      let slot := s.context.owners bidder
      { slot with leaf := indexedLeaf s slot.id } }

structure LiquidationRead where
  observation : Nat
  auctionStart : Nat
  displayStart : Nat
  elapsed : Nat
  paid : Nat
  deriving DecidableEq

def readClock (r : Report) (now : Nat) (leaf : Leaf) (obs : Nat) : LiquidationRead :=
  ⟨obs, if obs = 0 then 0 else auctionStart r leaf.clock obs,
    started r leaf.clock obs, elapsed r leaf.clock obs now, paid r leaf.clock obs⟩

def readOwner (s : State) (bidder : Nat) : LiquidationRead :=
  let ctx := context s
  let slot := ctx.owners bidder
  let leaf := touch slot.leaf
  let obs := if slot.id = 0 ∨ slot.retired = true ∨ slot.leaf.capital.commitment = 0 then 0
    else adverse ctx.report leaf.clock leaf.threshold
  readClock ctx.report ctx.now leaf obs

-- The prior successful takeover writes under the adverse observation captured
-- before cure. Its principal/commitment changes are supplied by its execution.
def recordTakeoverReward (s : State) (id observation reward : Nat) : State :=
  let alreadyPaid := paid s.context.report (indexedLeaf s id).clock observation
  let entry : Penalty := ⟨s.context.report.time observation, alreadyPaid + reward⟩
  { s with penalties := writeKey s.penalties id entry }

-- One loop iteration of the public batch, after its accounting checkpoint.
-- Fee bookkeeping is projected away. Settlement touches a live receiver or
-- clears a dead pointer, as in CommittedClaim.settle.
def claimOne (s : State) (bidId caller : Nat) : Nat × State :=
  let ctx := context s
  let bid := ctx.auction.bids bidId
  let slot := ctx.owners bid.bidder
  if s.claimed bidId then (slot.id, s)
  else
    let counted := { s with claimed := writeKey s.claimed bidId true
                            unclaimed := writeKey s.unclaimed bid.bidder (s.unclaimed bid.bidder - 1) }
    if filled ctx.auction bid = 0 then (slot.id, counted)
    else
      let moved := runClaim ctx bidId caller
      let written := commitClaim ctx s.index bidId caller
      let penaltyMap := match settle slot with
        | none => s.penalties
        | some receiver =>
          if effective receiver.clock = ctx.report.epoch ∧ moved.receiver.threshold < ctx.report.price
          then writeKey s.penalties moved.id ⟨0, 0⟩
          else s.penalties
      (moved.id, { counted with
        context := { s.context with
          cohort := moved.source
          remaining := moved.remaining
          lastId := max ctx.lastId moved.id
          owners := writeKey s.context.owners bid.bidder { slot with
            id := (written.owners bid.bidder).positionId, retired := false } }
        index := written.index
        penalties := penaltyMap })

def claimBatch (s : State) (caller : Nat) (ids : List Nat) : List Nat × State :=
  match ids with
  | [] => ([], s)
  | id :: rest =>
    let (position, next) := claimOne s id caller
    let (positions, final) := claimBatch next caller rest
    (position :: positions, final)

theorem prestate_read {s : State} {bidder : Nat} {receiver : Leaf}
    (live : settle ((context s).owners bidder) = some receiver) :
    readOwner s bidder =
      readClock s.context.report s.context.now receiver
        (adverse s.context.report receiver.clock receiver.threshold) := by
  unfold settle at live
  split at live
  · contradiction
  · rename_i retained
    have same := Option.some.inj live
    unfold readOwner
    dsimp only
    rw [ite_eq_right retained, same]
    rfl

theorem first_claim_writes {s : State} {bidId caller : Nat}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false) :
    let ctx := context s
    let bidder := (ctx.auction.bids bidId).bidder
    let moved := runClaim ctx bidId caller
    let (id, post) := claimOne s bidId caller
    id = moved.id ∧ (post.context.owners bidder).id = id ∧
    post.claimed bidId = true ∧ post.unclaimed bidder = s.unclaimed bidder - 1 ∧
    post.context.remaining = ctx.remaining - filled ctx.auction (ctx.auction.bids bidId) ∧
    (post.context.owners bidder).retired = false ∧ post.index id = moved.receiver ∧
    post.context.cohort = moved.source ∧ post.context.report = ctx.report ∧
    post.context.now = ctx.now ∧ post.context.auction = ctx.auction := by
  simp [claimOne, first, Nat.ne_of_gt winner.positive, commitClaim, writeKey, runClaim]
  exact ⟨rfl, rfl, rfl⟩

theorem recorded_winning_write {s : State} {bidId caller : Nat}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false) :
    let ctx := context s
    let bid := ctx.auction.bids bidId
    let fill := filled ctx.auction bid
    let moved := runClaim ctx bidId caller
    let (id, post) := claimOne s bidId caller
    moved.adapter = ctx.auction.adapter ∧ moved.bidId = bidId ∧ moved.bidder = bid.bidder ∧
    moved.feeBidId = bidId ∧ moved.feeFill = fill ∧ moved.cohortId = ctx.cohortId ∧
    0 < fill ∧ moved.share = lots fill ctx.auction.perLot ∧
    post.context.remaining = ctx.remaining - fill ∧
    (post.context.owners bid.bidder).id = id ∧ (id ≠ ctx.cohortId → post.index ctx.cohortId = moved.source) := by
  have writes := first_claim_writes (caller := caller) winner first
  obtain ⟨adapter, bid, owner, feeBid, feeFill, share, cohort, _, _, _⟩ :=
    recorded_bid_and_target (context s) bidId caller
  dsimp only at writes ⊢
  refine ⟨adapter, bid, owner, feeBid, feeFill, cohort, winner.positive, share,
    writes.2.2.2.2.1, writes.2.1, ?_⟩
  intro distinct
  have guarded : (context s).cohortId ≠ (runClaim (context s) bidId caller).id := by
    rw [← writes.1]
    exact Ne.symm distinct
  simp [claimOne, first, Nat.ne_of_gt winner.positive, commitClaim, writeKey, cohort, guarded]

theorem repeat_claim {s : State} {bidId caller : Nat}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false) :
    let (id, post) := claimOne s bidId caller
    claimBatch s caller [bidId, bidId] = ([id, id], post) := by
  have writes := first_claim_writes (caller := caller) winner first
  simp only [claimBatch]
  generalize claimOne s bidId caller = result at writes ⊢
  obtain ⟨id, post⟩ := result
  dsimp only at writes ⊢
  obtain ⟨_, owner, marked, _, _, _, _, _, _, _, auction⟩ := writes
  have again : claimOne post bidId caller = (id, post) := by
    rw [← auction] at owner
    simp only [claimOne, marked, ite_true]
    exact congrArg (fun position => (position, post)) owner
  rw [again]

theorem post_penalty_record {s : State} {bidId caller : Nat} {receiver : Leaf}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver)
    (openEpoch : effective receiver.clock ≠ s.context.report.epoch) :
    (claimOne s bidId caller).2.penalties = s.penalties := by
  simp [claimOne, first, Nat.ne_of_gt winner.positive, live, show (context s).report = s.context.report from rfl, openEpoch]

theorem poststate_read {s : State} {bidId caller : Nat}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false)
    (nonzero : (runClaim (context s) bidId caller).id ≠ 0)
    (capital : 0 < (runClaim (context s) bidId caller).receiver.capital.commitment)
    (penalty : (claimOne s bidId caller).2.penalties (claimOne s bidId caller).1 =
      ⟨(runClaim (context s) bidId caller).receiver.clock.penaltyTime,
        (runClaim (context s) bidId caller).receiver.clock.paid⟩) :
    let ctx := context s
    let leaf := (runClaim ctx bidId caller).receiver
    readOwner (claimOne s bidId caller).2 (ctx.auction.bids bidId).bidder =
      readClock ctx.report ctx.now leaf (adverse ctx.report leaf.clock leaf.threshold) := by
  let moved := runClaim (context s) bidId caller
  have touched : touch moved.receiver = moved.receiver := by
    change touch (runClaim (context s) bidId caller).receiver = _
    change touch moved.receiver = moved.receiver
    cases h : settle ((context s).owners ((context s).auction.bids bidId).bidder) <;>
      simp [moved, runClaim, h, touch]
  have writes := first_claim_writes (caller := caller) winner first
  generalize claimOne s bidId caller = result at writes penalty ⊢
  obtain ⟨id, post⟩ := result
  obtain ⟨idEq, owner, _, _, _, retired, index, _, report, now, _⟩ := writes
  have actual : indexedLeaf post id = moved.receiver := by
    unfold indexedLeaf
    rw [index, penalty]
  have present : id ≠ 0 := idEq ▸ nonzero
  change (post.context.owners (s.context.auction.bids bidId).bidder).id = id at owner
  change (post.context.owners (s.context.auction.bids bidId).bidder).retired = false at retired
  simp only [readOwner, context]
  change readClock post.context.report post.context.now
    (touch (indexedLeaf post (post.context.owners _).id)) _ = _
  simp only [owner, actual, touched, retired, report, now]
  simp [present, Nat.ne_of_gt capital, moved]
  rfl

theorem open_receiver {s : State} {bidId caller : Nat} {receiver : Leaf}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver)
    (distinct : (s.context.owners ((context s).auction.bids bidId).bidder).id ≠ s.context.cohortId)
    (before : receiver.threshold < s.context.report.price)
    (openEpoch : effective receiver.clock ≠ s.context.report.epoch)
    (after : (runClaim (context s) bidId caller).receiver.threshold < s.context.report.price) :
    let bidder := ((context s).auction.bids bidId).bidder
    let (id, post) := claimOne s bidId caller
    let old := readOwner s bidder
    let new := readOwner post bidder
    id = (s.context.owners bidder).id ∧ id ≠ s.context.cohortId ∧
    old.observation ≠ 0 ∧ new = old ∧ post.penalties id = s.penalties id := by
  let ctx := context s
  let bidder := (ctx.auction.bids bidId).bidder
  let slot := ctx.owners bidder
  let moved := runClaim ctx bidId caller
  have normal : touch slot.leaf = receiver ∧ slot.id ≠ 0 := by
    change settle slot = some receiver at live
    unfold settle at live
    split at live
    · contradiction
    · exact ⟨Option.some.inj live, fun zero => (by
        rename_i kept
        exact kept (Or.inl zero))⟩
  have fields : receiver.clock.penaltyTime = (s.penalties slot.id).started ∧
      receiver.clock.paid = (s.penalties slot.id).amount := by
    rw [← normal.1]
    exact ⟨rfl, rfl⟩
  have frame := merge_frame ctx bidId caller live
  have clock := open_liquidation ctx bidId caller winner.prices live before openEpoch after
  have recordFrame := post_penalty_record (caller := caller) winner first live openEpoch
  have writes := first_claim_writes (caller := caller) winner first
  dsimp only at frame clock writes
  have keeper : moved.id = slot.id := frame.1
  have penalty : (claimOne s bidId caller).2.penalties (claimOne s bidId caller).1 =
      ⟨moved.receiver.clock.penaltyTime, moved.receiver.clock.paid⟩ := by
    rw [recordFrame, writes.1, keeper]
    change s.penalties slot.id = ⟨moved.receiver.clock.penaltyTime, moved.receiver.clock.paid⟩
    rw [frame.2.2.2]
    simp only [sourceMergeClock, show ctx.report = s.context.report from rfl, openEpoch, false_and, ite_false]
    split <;> simp only [fields]
  have cap : 0 < moved.receiver.capital.commitment := by
    have old := settled_live live
    rw [frame.2.1]
    exact Nat.lt_of_lt_of_le old (Nat.le_add_right _ _)
  have nonzero : moved.id ≠ 0 := by rw [keeper]; exact normal.2
  have readPost := poststate_read winner first nonzero cap penalty
  dsimp only at readPost
  have readPre := prestate_read live
  dsimp only
  rw [writes.1, keeper, recordFrame]
  refine ⟨rfl, distinct, ?_, ?_, rfl⟩
  · rw [readPre]
    exact clock.1
  · rw [readPost, readPre, clock.2.1]
    have floor : moved.receiver.clock.floor = receiver.clock.floor := by
      rw [frame.2.2.2]
      simp only [sourceMergeClock, show ctx.report = s.context.report from rfl, openEpoch, false_and, ite_false]
      split <;> rfl
    simp only [readClock]
    rw [clock.2.2.1, clock.2.2.2.1, clock.2.2.2.2]
    simp only [auctionStart]
    rw [show (runClaim (context s) bidId caller).receiver.clock.floor = receiver.clock.floor from floor]
    rfl

theorem standalone_receiver {s : State} {bidId caller last : Nat}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false)
    (empty : settle ((context s).owners ((context s).auction.bids bidId).bidder) = none)
    (fresh : s.context.cohortId ≤ s.context.lastId)
    (defaultPenalty : s.penalties (s.context.lastId + 1) = ⟨0, 0⟩)
    (history : CohortHistory (context s).cohort.threshold
      { s.context.report with restart := 0 } (touch (context s).cohort).clock last) :
    let ctx := context s
    let cohort := touch ctx.cohort
    let obs := adverse ctx.report cohort.clock cohort.threshold
    let (id, post) := claimOne s bidId caller
    let actual := readOwner post (ctx.auction.bids bidId).bidder
    id = ctx.lastId + 1 ∧ id ≠ ctx.cohortId ∧ actual.observation = obs ∧
    actual.displayStart = started ctx.report cohort.clock obs ∧
    actual.elapsed = elapsed ctx.report cohort.clock obs ctx.now ∧ actual.paid = 0 := by
  let ctx := context s
  let moved := runClaim ctx bidId caller
  have frame := standalone_frame ctx bidId caller empty
  have inheritsClock := inherits winner caller empty last history
  have writes := first_claim_writes (caller := caller) winner first
  dsimp only at frame inheritsClock writes
  obtain ⟨idFresh, share, _, clock⟩ := frame
  have penalty : (claimOne s bidId caller).2.penalties (claimOne s bidId caller).1 =
      ⟨moved.receiver.clock.penaltyTime, moved.receiver.clock.paid⟩ := by
    have unchanged : (claimOne s bidId caller).2.penalties = s.penalties := by
      simp [claimOne, first, Nat.ne_of_gt winner.positive, empty]
    rw [unchanged, writes.1, idFresh, clock]
    exact defaultPenalty
  have nonzero : moved.id ≠ 0 := by rw [idFresh]; omega
  have cap : 0 < moved.receiver.capital.commitment := by
    rw [share]
    exact Nat.mul_pos winner.positive winner.commitment
  have readPost := poststate_read winner first nonzero cap penalty
  dsimp only at readPost ⊢
  rw [writes.1, idFresh, readPost, inheritsClock.2.2.1]
  have distinct : ctx.lastId + 1 ≠ ctx.cohortId := by
    change ctx.cohortId ≤ ctx.lastId at fresh
    omega
  exact ⟨rfl, distinct, rfl, inheritsClock.2.2.2.1, inheritsClock.2.2.2.2.1,
    inheritsClock.2.2.2.2.2⟩

-- The same-batch source rekey precedes the receiver touch. The credited
-- threshold and observed stamp are present in the reinserted receiver row.
theorem represented_receiver_write {s : State} {bidId caller : Nat} {receiver : Leaf}
    {root rekeyed : TreeClock.Tree} {cohort actual : TreeClock.Row}
    {sourcePath receiverPath : List Bool} {pruned receiverRest : Option TreeClock.Tree}
    (winner : Winning (context s) bidId) (first : s.claimed bidId = false)
    (live : settle ((context s).owners ((context s).auction.bids bidId).bidder) = some receiver)
    (unique : TreeClock.UniqueRows root)
    (before : TreeClock.receiverRow (context s) bidId receiver ∈ TreeClock.rows 0 root)
    (sourceId : cohort.1.id = (context s).cohortId)
    (distinct : (TreeClock.receiverRow (context s) bidId receiver).1.id ≠ (context s).cohortId)
    (detach : TreeClock.remove 0 sourcePath root = some (cohort, pruned))
    (rekey : TreeClock.putBack cohort cohort.1.price
      (decide (0 < (runClaim (context s) bidId caller).remaining)) pruned = some rekeyed)
    (takeReceiver : TreeClock.remove 0 receiverPath rekeyed = some (actual, receiverRest))
    (receiverId : actual.1.id = (TreeClock.receiverRow (context s) bidId receiver).1.id) :
    let (id, post) := claimOne s bidId caller
    let leaf := post.index id
    let (tree, clock) := TreeClock.finishMerge (context s) actual.1.id receiver actual.2
      leaf.threshold receiverRest
    actual.2 = receiver.clock.observed ∧
    (⟨leaf.threshold, id⟩, leaf.clock.observed) ∈ TreeClock.rows 0 tree ∧
    clock = leaf.clock := by
  have writes := first_claim_writes (caller := caller) winner first
  dsimp only at writes ⊢
  rw [writes.2.2.2.2.2.2.1, writes.1]
  obtain ⟨observed, row, clock, _⟩ :=
    TreeClock.committed_receiving_epoch live unique before sourceId distinct detach rekey takeReceiver receiverId
  exact ⟨observed, row, clock⟩

#print axioms represented_receiver_write
#print axioms standalone_receiver
#print axioms poststate_read
#print axioms open_receiver
#print axioms recorded_winning_write
#print axioms prestate_read
#print axioms first_claim_writes
#print axioms repeat_claim
#print axioms post_penalty_record

end Inv10.ClaimSettlement
