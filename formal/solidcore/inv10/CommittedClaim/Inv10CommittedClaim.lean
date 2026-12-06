import Inv10Comparison

namespace Inv10.CommittedClaim
open Comparison

structure Bid where
  bidder : Nat
  priorLots : Nat
  requested : Nat

structure Auction where
  adapter : Nat
  accepted : Nat
  perLot : Capital
  bids : Nat → Bid

def filled (auction : Auction) (bid : Bid) :=
  min (bid.priorLots + bid.requested) auction.accepted - min bid.priorLots auction.accepted

structure Leaf where
  capital : Capital
  threshold : Nat
  clock : Clock
  ancestors : List Nat := []

def touch (leaf : Leaf) : Leaf :=
  { leaf with
    clock := { leaf.clock with observed := leaf.ancestors.foldl max leaf.clock.observed }
    ancestors := [] }

structure Slot where
  id : Nat
  target : Nat
  leaf : Leaf
  retired : Bool

def targetHealth (target : Nat) := if target = 0 then bps else target

def settle (slot : Slot) : Option Leaf :=
  if slot.id = 0 ∨ slot.retired = true ∨ slot.leaf.capital.commitment = 0 then none
  else some (touch slot.leaf)

structure Context where
  auction : Auction
  cohortId : Nat
  remaining : Nat
  cohort : Leaf
  owners : Nat → Slot
  lastId : Nat
  report : Report
  cachedPrice : Nat
  multiplier : Nat
  now : Nat
  validUntil : Nat

-- Sealing observes the cached quote only if it is still valid. Subsequent
-- operating acceptances update both reads in the same transaction.
def sealReport (cachedPrice now validUntil : Nat) : Report :=
  if now < validUntil then record emptyReport cachedPrice now else emptyReport

def OperatingPrices (ctx : Context) : Prop :=
  ctx.report.price = ctx.cachedPrice ∨
    (ctx.report.epoch = 0 ∧ ctx.report.price = 0 ∧ ctx.validUntil ≤ ctx.now)

theorem sealed_prices (ctx : Context) (sealedAt : Nat) (later : sealedAt ≤ ctx.now)
    (report : ctx.report = sealReport ctx.cachedPrice sealedAt ctx.validUntil) :
    OperatingPrices ctx := by
  unfold OperatingPrices
  rw [report]
  by_cases valid : sealedAt < ctx.validUntil
  · exact Or.inl (by simp [sealReport, valid, record])
  · exact Or.inr ⟨by simp [sealReport, valid, emptyReport],
      by simp [sealReport, valid, emptyReport], by omega⟩

def acceptOperatingReport (prior : Report) (cachedPrice time previousValidUntil : Nat) : Report :=
  let restart := if previousValidUntil ≤ time then time else prior.restart
  record { prior with restart } cachedPrice time

theorem accepted_prices (ctx : Context) (prior : Report) (time previousValidUntil : Nat)
    (report : ctx.report = acceptOperatingReport prior ctx.cachedPrice time previousValidUntil) :
    OperatingPrices ctx :=
  Or.inl (congrArg Report.price report)

def sourceMergeClock (ctx : Context) (receiver : Clock) (threshold : Nat) : Clock :=
  let epoch := effective receiver
  let stamped :=
    if epoch = ctx.report.epoch ∧ threshold < ctx.report.price then
      ⟨epoch - 1, epoch - 1, ctx.now, 0, 0⟩
    else { receiver with observed := epoch, mutation := epoch }
  if ctx.cachedPrice ≤ threshold ∧ ctx.now < ctx.validUntil then
    { stamped with mutation := ctx.report.epoch }
  else stamped

theorem merge_clock_on_source_domain {ctx : Context} (prices : OperatingPrices ctx)
    (receiver : Clock) (threshold : Nat) :
    sourceMergeClock ctx receiver threshold =
      mergeClock ctx.report receiver threshold ctx.now ctx.validUntil := by
  rcases prices with same | ⟨_, _, expired⟩
  · simp [sourceMergeClock, mergeClock, same]
  · simp [sourceMergeClock, mergeClock, Nat.not_lt.mpr expired]

structure Claim where
  adapter : Nat
  bidId : Nat
  bidder : Nat
  feeBidId : Nat
  feeFill : Nat
  cohortId : Nat
  share : Capital
  remaining : Nat
  source : Leaf
  id : Nat
  target : Nat
  receiver : Leaf

-- Fee settlement touches the leaf and changes accounting outside this projection.
-- The finalized bid fields and prefix are read again for the fee detachment.
def runClaim (ctx : Context) (bidId _caller : Nat) : Claim :=
  let bid := ctx.auction.bids bidId
  let slot := ctx.owners bid.bidder
  let receiver := settle slot
  let source := touch ctx.cohort
  let feeBid := ctx.auction.bids bidId
  let fill := filled ctx.auction bid
  let share := lots fill ctx.auction.perLot
  let splitSource := { source with capital := (move source.capital ⟨0, 0⟩ share).1 }
  let (id, leaf) := match receiver with
    | none =>
      let created : Leaf := ⟨share, source.threshold, initialClock ctx.report, []⟩
      (ctx.lastId + 1, { created with clock := {
        created.clock with observed := source.clock.observed, mutation := source.clock.mutation } })
    | some to =>
      let capital := (move source.capital to.capital share).2
      let threshold := maxPrice capital ctx.multiplier
      (slot.id, ⟨capital, threshold, sourceMergeClock ctx to.clock threshold, []⟩)
  ⟨ctx.auction.adapter, bidId, bid.bidder, bidId, filled ctx.auction feeBid, ctx.cohortId, share,
    ctx.remaining - fill, splitSource, id, slot.target, leaf⟩

-- Project the owner account and index mappings at the return boundary.
-- The keyed index abstracts positions[id].node and the associated clock mappings.
def writeKey {α : Type} (entries : Nat → α) (key : Nat) (value : α) : Nat → α :=
  fun query => if query = key then value else entries query

structure OwnerAccount where
  positionId : Nat
  target : Nat
  deriving DecidableEq

structure ClaimStorage where
  owners : Nat → OwnerAccount
  index : Nat → Leaf

-- A projected internal node has two direct leaf children. Their nearest
-- ancestor entry represents the same parent; pushing clears it on both paths
-- and raises both child tags. REP and commitment stay in the leaves.
def pushParent (epoch : Nat) (leaf : Leaf) : Leaf :=
  { leaf with
    clock := { leaf.clock with observed := max leaf.clock.observed epoch }
    ancestors := leaf.ancestors.drop 1 }

theorem push_preserves_normalized (leaf : Leaf) (epoch : Nat) (rest : List Nat)
    (path : leaf.ancestors = epoch :: rest) : touch (pushParent epoch leaf) = touch leaf := by
  simp [touch, pushParent, path]

def pushShared (index : Nat → Leaf) (left right : Nat) : Nat → Leaf :=
  let l := index left
  let r := index right
  match l.ancestors, r.ancestors with
  | epoch :: path, siblingEpoch :: siblingPath =>
    if epoch = siblingEpoch ∧ path = siblingPath then
      writeKey (writeKey index left (pushParent epoch l)) right (pushParent epoch r)
    else index
  | _, _ => index

theorem shared_push_preserves_normalized (index : Nat → Leaf) (left right id : Nat) :
    touch (pushShared index left right id) = touch (index id) := by
  cases leftTag : (index left).ancestors with
  | nil => simp [pushShared, leftTag]
  | cons epoch leftPath =>
    cases rightTag : (index right).ancestors with
    | nil => simp [pushShared, leftTag, rightTag]
    | cons siblingEpoch rightPath =>
      by_cases same : epoch = siblingEpoch
      · subst siblingEpoch
        by_cases commonPath : leftPath = rightPath
        · simp only [pushShared, leftTag, rightTag, commonPath, true_and, ite_true, writeKey]
          split
          · subst id
            exact push_preserves_normalized _ _ _ rightTag
          · split
            · subst id
              exact push_preserves_normalized _ _ _ leftTag
            · rfl
        · simp [pushShared, leftTag, rightTag, commonPath]
      · simp [pushShared, leftTag, rightTag, same]

def pushPaths (index : Nat → Leaf) (paths : List (Nat × Nat)) : Nat → Leaf :=
  paths.foldl (fun entries (left, right) => pushShared entries left right) index

theorem pushes_preserve_normalized (index : Nat → Leaf) (paths : List (Nat × Nat)) (id : Nat) :
    touch (pushPaths index paths id) = touch (index id) := by
  induction paths generalizing index with
  | nil => rfl
  | cons pair rest ih =>
    exact (ih (pushShared index pair.1 pair.2)).trans (shared_push_preserves_normalized _ _ _ _)

def commitClaim (ctx : Context) (index : Nat → Leaf) (bidId caller : Nat)
    (pushes : List (Nat × Nat) := []) : ClaimStorage :=
  let moved := runClaim ctx bidId caller
  let owners := fun owner => OwnerAccount.mk (ctx.owners owner).id (ctx.owners owner).target
  let debited := writeKey (pushPaths index pushes) moved.cohortId moved.source
  let credited := writeKey debited moved.id moved.receiver
  { owners := writeKey owners moved.bidder { (owners moved.bidder) with positionId := moved.id }
    index := credited }

def readPosition (storage : ClaimStorage) (owner : Nat) :=
  let account := storage.owners owner
  (account.positionId, targetHealth account.target, storage.index account.positionId)

-- The numeric guards here are the ones used by the projection. The README
-- lists the operational and representation conditions for using it.
structure Winning (ctx : Context) (bidId : Nat) : Prop where
  bidder : (ctx.auction.bids bidId).bidder ≠ 0
  positive : 0 < filled ctx.auction (ctx.auction.bids bidId)
  fits : filled ctx.auction (ctx.auction.bids bidId) ≤ ctx.remaining
  rep : 0 < ctx.auction.perLot.rep
  commitment : 0 < ctx.auction.perLot.commitment
  multiplier : 0 < ctx.multiplier
  aligned : ctx.multiplier ∣ ctx.auction.perLot.rep * bps
  gridCapital : ctx.cohort.capital = lots ctx.remaining ctx.auction.perLot
  gridPrice : ctx.cohort.threshold = maxPrice ctx.auction.perLot ctx.multiplier
  prices : OperatingPrices ctx

theorem recorded_bid_and_target (ctx : Context) (bidId caller : Nat) :
    let bid := ctx.auction.bids bidId
    let fill := filled ctx.auction bid
    let result := runClaim ctx bidId caller
    result.adapter = ctx.auction.adapter ∧ result.bidId = bidId ∧ result.bidder = bid.bidder ∧
    result.feeBidId = bidId ∧ result.feeFill = fill ∧ result.share = lots fill ctx.auction.perLot ∧
    result.cohortId = ctx.cohortId ∧ result.remaining = ctx.remaining - fill ∧
    result.target = (ctx.owners bid.bidder).target ∧
    targetHealth result.target = targetHealth (ctx.owners bid.bidder).target := by
  exact ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

theorem permissionless (ctx : Context) (bidId first second : Nat) :
    runClaim ctx bidId first = runClaim ctx bidId second := rfl

theorem source_frame {ctx bidId} (winner : Winning ctx bidId) (caller : Nat) :
    let result := runClaim ctx bidId caller
    result.source.capital = lots result.remaining ctx.auction.perLot ∧
    result.source.threshold = ctx.cohort.threshold ∧ result.source.clock = (touch ctx.cohort).clock := by
  simp [runClaim, touch, winner.gridCapital, lot_accounting]

theorem standalone_frame (ctx : Context) (bidId caller : Nat)
    (empty : settle (ctx.owners (ctx.auction.bids bidId).bidder) = none) :
    let result := runClaim ctx bidId caller
    result.id = ctx.lastId + 1 ∧ result.receiver.capital = result.share ∧
    result.receiver.threshold = ctx.cohort.threshold ∧
    result.receiver.clock = splitClock (touch ctx.cohort).clock := by
  simp [runClaim, empty, touch, splitClock, initialClock]

theorem merge_frame (ctx : Context) (bidId caller : Nat) {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver) :
    let result := runClaim ctx bidId caller
    result.id = (ctx.owners (ctx.auction.bids bidId).bidder).id ∧
    result.receiver.capital = (move ctx.cohort.capital receiver.capital result.share).2 ∧
    result.receiver.threshold = maxPrice result.receiver.capital ctx.multiplier ∧
    result.receiver.clock =
      sourceMergeClock ctx receiver.clock result.receiver.threshold := by
  simp [runClaim, live, touch, move]

theorem committed_position (ctx : Context) (index : Nat → Leaf) (bidId claimant : Nat)
    (thirdParty : claimant ≠ (ctx.auction.bids bidId).bidder)
    (pushes : List (Nat × Nat) := []) :
    let bidder := (ctx.auction.bids bidId).bidder
    let storage := commitClaim ctx index bidId claimant pushes
    let moved := runClaim ctx bidId claimant
    readPosition storage bidder =
      (moved.id, targetHealth (ctx.owners bidder).target, moved.receiver) ∧
    storage.owners claimant = ⟨(ctx.owners claimant).id, (ctx.owners claimant).target⟩ ∧
    (moved.id ≠ ctx.cohortId → storage.index ctx.cohortId = moved.source) ∧
    (∀ id, id ≠ moved.id → id ≠ ctx.cohortId → touch (storage.index id) = touch (index id)) := by
  have bidderEq : (runClaim ctx bidId claimant).bidder = (ctx.auction.bids bidId).bidder := rfl
  have cohortEq : (runClaim ctx bidId claimant).cohortId = ctx.cohortId := rfl
  simp only [commitClaim, readPosition, writeKey, bidderEq, cohortEq, eq_self, ite_true,
    ite_eq_right thirdParty, true_and]
  exact ⟨fun distinct => ite_eq_right (Ne.symm distinct), fun id other source => by
    rw [ite_eq_right other, ite_eq_right source]
    exact pushes_preserve_normalized index pushes id⟩

theorem committed_fresh (ctx : Context) (index : Nat → Leaf) (bidId claimant : Nat)
    (thirdParty : claimant ≠ (ctx.auction.bids bidId).bidder)
    (empty : settle (ctx.owners (ctx.auction.bids bidId).bidder) = none)
    (pushes : List (Nat × Nat) := []) :
    let bidder := (ctx.auction.bids bidId).bidder
    let (id, target, leaf) := readPosition (commitClaim ctx index bidId claimant pushes) bidder
    id = ctx.lastId + 1 ∧ target = targetHealth (ctx.owners bidder).target ∧
    leaf.capital = lots (filled ctx.auction (ctx.auction.bids bidId)) ctx.auction.perLot ∧
    leaf.threshold = ctx.cohort.threshold ∧ leaf.clock = splitClock (touch ctx.cohort).clock := by
  dsimp only
  rw [(committed_position ctx index bidId claimant thirdParty pushes).1]
  obtain ⟨id, capital, threshold, clock⟩ := standalone_frame ctx bidId claimant empty
  exact ⟨id, rfl, capital, threshold, clock⟩

theorem committed_merge (ctx : Context) (index : Nat → Leaf) (bidId claimant : Nat)
    (thirdParty : claimant ≠ (ctx.auction.bids bidId).bidder) {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (pushes : List (Nat × Nat) := []) :
    let bidder := (ctx.auction.bids bidId).bidder
    let (id, target, leaf) := readPosition (commitClaim ctx index bidId claimant pushes) bidder
    id = (ctx.owners bidder).id ∧ target = targetHealth (ctx.owners bidder).target ∧
    leaf.capital = (move ctx.cohort.capital receiver.capital
      (lots (filled ctx.auction (ctx.auction.bids bidId)) ctx.auction.perLot)).2 ∧
    leaf.threshold = maxPrice leaf.capital ctx.multiplier ∧
    leaf.clock = sourceMergeClock ctx receiver.clock leaf.threshold := by
  dsimp only
  rw [(committed_position ctx index bidId claimant thirdParty pushes).1]
  obtain ⟨id, capital, threshold, clock⟩ := merge_frame ctx bidId claimant live
  exact ⟨id, rfl, capital, threshold, clock⟩

theorem merge_ignores_cohort_history (ctx : Context) (bidId caller : Nat) (other : Clock)
    (ancestors : List Nat) {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver) :
    let changed := { ctx with cohort := { ctx.cohort with clock := other, ancestors := ancestors } }
    (runClaim changed bidId caller).receiver = (runClaim ctx bidId caller).receiver := by
  simp [runClaim, live, touch, move, sourceMergeClock]
  rfl

theorem settled_live {slot : Slot} {receiver : Leaf} (live : settle slot = some receiver) :
    0 < receiver.capital.commitment := by
  unfold settle at live
  split at live
  · contradiction
  · rename_i retained
    have same := Option.some.inj live
    rw [← same]
    simp only [touch]
    omega

theorem inherits {ctx bidId} (winner : Winning ctx bidId) (caller : Nat)
    (empty : settle (ctx.owners (ctx.auction.bids bidId).bidder) = none)
    (last : Nat)
    (history : CohortHistory ctx.cohort.threshold { ctx.report with restart := 0 } (touch ctx.cohort).clock last) :
    let result := runClaim ctx bidId caller
    let obs := adverse ctx.report (touch ctx.cohort).clock ctx.cohort.threshold
    result.receiver.threshold = maxPrice result.share ctx.multiplier ∧
    effective result.receiver.clock = effective (touch ctx.cohort).clock ∧
    adverse ctx.report result.receiver.clock result.receiver.threshold = obs ∧
    started ctx.report result.receiver.clock obs = started ctx.report (touch ctx.cohort).clock obs ∧
    elapsed ctx.report result.receiver.clock obs ctx.now =
      elapsed ctx.report (touch ctx.cohort).clock obs ctx.now ∧
    paid ctx.report result.receiver.clock obs = 0 := by
  obtain ⟨_, _, threshold, clock⟩ := standalone_frame ctx bidId caller empty
  dsimp only at threshold clock ⊢
  rw [threshold, clock]
  refine ⟨?_, rfl, ?_⟩
  · rw [winner.gridPrice]
    exact (aligned_lot_price _ _ _ winner.positive winner.aligned).symm
  obtain ⟨observation, start, age⟩ := split_inherits ctx.report (touch ctx.cohort).clock
    ctx.cohort.threshold ctx.now (history_bounds history).2.1
  exact ⟨observation, start, age, by simp [paid, splitClock]; exact ite_self 0⟩

theorem open_liquidation (ctx : Context) (bidId caller : Nat) {receiver : Leaf}
    (prices : OperatingPrices ctx)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (before : receiver.threshold < ctx.report.price)
    (openEpoch : effective receiver.clock ≠ ctx.report.epoch)
    (after : (runClaim ctx bidId caller).receiver.threshold < ctx.report.price) :
    let out := (runClaim ctx bidId caller).receiver
    let obs := adverse ctx.report receiver.clock receiver.threshold
    obs ≠ 0 ∧ adverse ctx.report out.clock out.threshold = obs ∧
    started ctx.report out.clock obs = started ctx.report receiver.clock obs ∧
    elapsed ctx.report out.clock obs ctx.now = elapsed ctx.report receiver.clock obs ctx.now ∧
    paid ctx.report out.clock obs = paid ctx.report receiver.clock obs := by
  have clock := (merge_frame ctx bidId caller live).2.2.2
  dsimp only at clock ⊢
  rw [clock, merge_clock_on_source_domain prices]
  exact ⟨by simp [adverse, Nat.not_le.mpr before, openEpoch],
    still_distressed _ _ _ _ _ _ before after openEpoch⟩

theorem fresh_healthy (ctx : Context) (bidId caller : Nat) {receiver : Leaf}
    (prices : OperatingPrices ctx)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (bounded : effective receiver.clock ≤ ctx.report.epoch)
    (healthy : ctx.cachedPrice ≤ (runClaim ctx bidId caller).receiver.threshold)
    (fresh : ctx.now < ctx.validUntil) :
    let out := (runClaim ctx bidId caller).receiver
    let obs := adverse ctx.report out.clock out.threshold
    effective out.clock = ctx.report.epoch ∧ obs = 0 ∧
    started ctx.report out.clock obs = 0 ∧ elapsed ctx.report out.clock obs ctx.now = 0 := by
  have clock := (merge_frame ctx bidId caller live).2.2.2
  dsimp only at clock ⊢
  rw [clock, merge_clock_on_source_domain prices]
  have same := prices.resolve_right (fun unobserved => Nat.not_lt.mpr unobserved.2.2 fresh)
  exact healthy_merge_clears _ _ _ _ _ bounded (same ▸ healthy) fresh

theorem fresh_healthy_next (ctx : Context) (bidId caller price time : Nat) {receiver : Leaf}
    (prices : OperatingPrices ctx)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (bounded : effective receiver.clock ≤ ctx.report.epoch)
    (healthy : ctx.cachedPrice ≤ (runClaim ctx bidId caller).receiver.threshold)
    (fresh : ctx.now < ctx.validUntil)
    (unhealthy : (runClaim ctx bidId caller).receiver.threshold < price)
    (floorBound : (runClaim ctx bidId caller).receiver.clock.floor ≤ time)
    (restartBound : ctx.report.restart ≤ time) :
    let out := (runClaim ctx bidId caller).receiver
    let next := record ctx.report price time
    adverse next out.clock out.threshold = next.epoch ∧
    started next out.clock next.epoch = time := by
  have stamped := (fresh_healthy ctx bidId caller prices live bounded healthy fresh).1
  have first := next_adverse ctx.report (record ctx.report price time)
    (runClaim ctx bidId caller).receiver.clock
    (runClaim ctx bidId caller).receiver.threshold time rfl stamped unhealthy
    (by simpa [record] using floorBound) (by simpa [record] using restartBound)
  exact ⟨first.1, by simpa [record] using first.2.1⟩

theorem expired_healthy (ctx : Context) (bidId caller : Nat) {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (healthy : ctx.report.price ≤ (runClaim ctx bidId caller).receiver.threshold)
    (expired : ctx.validUntil ≤ ctx.now) :
    let out := (runClaim ctx bidId caller).receiver
    effective out.clock = effective receiver.clock ∧ adverse ctx.report out.clock out.threshold = 0 := by
  have clock := (merge_frame ctx bidId caller live).2.2.2
  dsimp only at clock ⊢
  rw [clock]
  simp [sourceMergeClock, effective, Nat.not_lt.mpr healthy, Nat.not_lt.mpr expired,
    adverse, healthy]

-- A positive first winner can reach either branch after sealing with no
-- observation. The expired cache is irrelevant even when above the threshold.
theorem expired_seal_winner {ctx bidId} (winner : Winning ctx bidId) (caller sealedAt : Nat)
    (expired : ctx.validUntil ≤ sealedAt) (later : sealedAt ≤ ctx.now)
    (sealed : ctx.report = sealReport ctx.cachedPrice sealedAt ctx.validUntil) :
    let out := runClaim ctx bidId caller
    let obs := adverse ctx.report out.receiver.clock out.receiver.threshold
    0 < out.share.commitment ∧ obs = 0 ∧
    started ctx.report out.receiver.clock obs = 0 ∧
    elapsed ctx.report out.receiver.clock obs ctx.now = 0 ∧
    (∀ receiver, settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver →
      out.receiver.clock =
        { receiver.clock with observed := effective receiver.clock
                              mutation := effective receiver.clock }) := by
  have empty : ctx.report = emptyReport := by
    simpa [sealReport, Nat.not_lt.mpr expired] using sealed
  have priceZero : ctx.report.price = 0 := by simp [empty, emptyReport]
  have stale : ¬ ctx.now < ctx.validUntil := by omega
  refine ⟨Nat.mul_pos winner.positive winner.commitment, ?_, ?_, ?_, ?_⟩
  · simp [adverse, priceZero]
  · simp [adverse, priceZero, started]
  · simp [adverse, priceZero, elapsed]
  · intro receiver live
    rw [(merge_frame ctx bidId caller live).2.2.2]
    simp [sourceMergeClock, priceZero, stale]

-- An accepted healthy observation can be represented by a lazy tag on the
-- receiver's path. The earlier tags and mutation stamp survive until touch.
def tagReceiver (slot : Slot) (report : Report) : Slot :=
  if report.price ≤ slot.leaf.threshold then
    { slot with leaf := { slot.leaf with ancestors := slot.leaf.ancestors ++ [report.epoch] } }
  else slot

inductive AcceptedReceiver (ctx : Context) (bidId : Nat) : Prop where
  | accept (prior : Report) (slot : Slot) (price time : Nat)
      (report : ctx.report = record prior price time)
      (tagged : ctx.owners (ctx.auction.bids bidId).bidder = tagReceiver slot (record prior price time))
      (healthy : price ≤ slot.leaf.threshold)
      (bounded : effective (touch slot.leaf).clock ≤ prior.epoch) :
      AcceptedReceiver ctx bidId

theorem latest_healthy_receiver {ctx bidId receiver}
    (accepted : AcceptedReceiver ctx bidId)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver) :
    effective receiver.clock = ctx.report.epoch := by
  obtain ⟨prior, slot, price, time, report, tagged, healthy, bounded⟩ := accepted
  rw [tagged] at live
  unfold settle at live
  split at live
  · contradiction
  · rw [← Option.some.inj live, report]
    have observed := Nat.le_trans (Nat.le_max_left _ _) bounded
    have mutation := Nat.le_trans (Nat.le_max_right _ _) bounded
    simp only [effective, touch, tagReceiver, record, healthy, ↓reduceIte] at observed mutation ⊢
    rw [List.foldl_append]
    simp only [List.foldl_cons, List.foldl_nil]
    rw [Nat.max_eq_right (Nat.le_succ_of_le observed),
      Nat.max_eq_left (Nat.le_succ_of_le mutation)]

-- Change only the selected bidder's receiving slot. The adapter, bid lookup,
-- clearing, cohort and clock environment remain shared.
def withoutSlot (ctx : Context) (bidId : Nat) : Context :=
  { ctx with owners := fun owner =>
    let slot := ctx.owners owner
    if owner = (ctx.auction.bids bidId).bidder then { slot with id := 0 } else slot }

theorem fresh_distress_same_winner {ctx bidId} (winner : Winning ctx bidId)
    (caller standaloneCaller last now principal : Nat) {receiver : Leaf}
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (history : CohortHistory ctx.cohort.threshold { ctx.report with restart := 0 } (touch ctx.cohort).clock last)
    (ordered : last ≤ ctx.now) (restart : ctx.report.restart ≤ ctx.now)
    (accepted : AcceptedReceiver ctx bidId)
    (before : receiver.threshold = maxPrice receiver.capital ctx.multiplier)
    (healthy : ctx.report.price ≤ receiver.threshold)
    (after : (runClaim ctx bidId caller).receiver.threshold < ctx.report.price) :
    let merged := runClaim ctx bidId caller
    let alone := runClaim (withoutSlot ctx bidId) bidId standaloneCaller
    let obs := adverse ctx.report alone.receiver.clock alone.receiver.threshold
    merged.adapter = alone.adapter ∧ merged.bidId = alone.bidId ∧ merged.bidder = alone.bidder ∧
    merged.share = alone.share ∧ targetHealth merged.target = targetHealth alone.target ∧
    obs ≠ 0 ∧ ctx.report.time obs ≤ ctx.now ∧
    adverse ctx.report merged.receiver.clock merged.receiver.threshold = ctx.report.epoch ∧
    started ctx.report merged.receiver.clock ctx.report.epoch = ctx.now ∧
    paid ctx.report merged.receiver.clock ctx.report.epoch = 0 ∧
    elapsed ctx.report merged.receiver.clock ctx.report.epoch now = now - ctx.now ∧
    vested principal 0 (elapsed ctx.report merged.receiver.clock ctx.report.epoch now) ≤
      vested principal 0 (elapsed ctx.report alone.receiver.clock obs now) ∧
    takeRewardBudget principal 0 0 = 0 ∧
    vested principal 0 auctionDuration = principal ∧
    (∀ age, 0 < principal → age < auctionDuration → vested principal 0 age < principal) := by
  let fill := filled ctx.auction (ctx.auction.bids bidId)
  have stamp := latest_healthy_receiver accepted live
  have receiverLive := settled_live live
  have empty : settle ((withoutSlot ctx bidId).owners (ctx.auction.bids bidId).bidder) = none := by
    simp [withoutSlot, settle]
  obtain ⟨_, _, alonePrice, aloneClock⟩ :=
    standalone_frame (withoutSlot ctx bidId) bidId standaloneCaller empty
  obtain ⟨_, balance, mergePrice, mergeClockEq⟩ := merge_frame ctx bidId caller live
  have priceEq : (runClaim ctx bidId caller).receiver.threshold =
      maxPrice (combined receiver.capital fill ctx.auction.perLot) ctx.multiplier := by
    rw [mergePrice, balance]
    rfl
  rw [winner.gridPrice] at history
  have comparison := same_bid_no_faster receiver.clock receiver.capital ctx.auction.perLot fill
    ctx.multiplier ctx.now now ctx.validUntil principal winner.positive winner.multiplier
    receiverLive winner.commitment winner.aligned history ordered stamp (before ▸ healthy)
    (priceEq ▸ after)
  have splitPrice : (runClaim (withoutSlot ctx bidId) bidId standaloneCaller).receiver.threshold =
      maxPrice (lots fill ctx.auction.perLot) ctx.multiplier := by
    rw [alonePrice]
    exact winner.gridPrice.trans (aligned_lot_price _ _ _ winner.positive winner.aligned).symm
  have latest := Nat.le_trans ((history_bounds history).2.2.2 _ (Nat.le_refl _)) ordered
  have positiveEpoch : 0 < ctx.report.epoch := by
    apply Nat.pos_of_ne_zero
    intro epochZero
    have impossible := (history_bounds history).2.2.1
    have lotHealthy : ctx.report.price ≤ maxPrice (lots fill ctx.auction.perLot) ctx.multiplier := by
      rw [aligned_lot_price _ _ _ winner.positive winner.aligned]
      apply Nat.le_of_not_gt
      intro adversePrice
      have stampBefore : effective (touch ctx.cohort).clock < ctx.report.epoch :=
        impossible adversePrice
      omega
    exact (Nat.not_le.mpr (priceEq ▸ after)) (combined_healthy _ _ _ _ _ winner.multiplier
      receiverLive (Nat.mul_pos winner.positive winner.commitment) (before ▸ healthy) lotHealthy)
  have display := (newly_distressed ctx.report receiver.clock _ ctx.now ctx.validUntil
    stamp positiveEpoch after latest restart).2.1
  dsimp only at aloneClock ⊢
  rw [mergeClockEq, merge_clock_on_source_domain winner.prices, priceEq, aloneClock, splitPrice]
  obtain ⟨_, adverseObs, seen, _, mergeObs, penalty, elapsedEq, vesting⟩ := comparison
  have targetEq : (runClaim ctx bidId caller).target =
      (runClaim (withoutSlot ctx bidId) bidId standaloneCaller).target := by
    simp [runClaim, withoutSlot]
  have hour := fresh_vesting principal 0 0 (Nat.le_refl _)
  exact ⟨rfl, rfl, rfl, rfl, congrArg targetHealth targetEq, adverseObs, seen, mergeObs,
    priceEq ▸ display, penalty, elapsedEq, vesting, hour.1, hour.2.2,
    fun age pos early => full_vesting_requires_hour principal age pos early⟩

-- Ordinary creation and imports use the allocation stamp, without the
-- winning-claim overwrite of the two epoch fields.
theorem first_applicable_observation (r : Report) (threshold price time : Nat)
    (unhealthy : threshold < price) :
    let created := initialClock r
    let next := record r price time
    adverse r created threshold = 0 ∧ adverse next created threshold = next.epoch ∧
    auctionStart next created next.epoch = time := by
  have initialized := new_position r threshold
  exact ⟨initialized.2, by simp [adverse, record, initialized.1, Nat.not_le.mpr unhealthy],
    by simp [auctionStart, record, initialClock]⟩

-- After a skipped sealing observation an import can first become distressed
-- at the next accepted report. A fresh sealing observation uses the same
-- allocation stamp and the sealing timestamp.
theorem first_import_observation (cachedPrice sealedAt validUntil threshold : Nat) :
    let created := initialClock emptyReport
    let sealed := sealReport cachedPrice sealedAt validUntil
    (sealedAt < validUntil → threshold < cachedPrice →
      adverse sealed created threshold = sealed.epoch ∧
      auctionStart sealed created sealed.epoch = sealedAt) ∧
    (validUntil ≤ sealedAt → ∀ price time, threshold < price →
      let next := record sealed price time
      adverse sealed created threshold = 0 ∧ adverse next created threshold = next.epoch ∧
      auctionStart next created next.epoch = time) := by
  constructor
  · intro valid unhealthy
    simpa [sealReport, valid] using
      (first_applicable_observation emptyReport threshold cachedPrice sealedAt unhealthy).2
  · intro expired price time unhealthy
    simpa [sealReport, Nat.not_lt.mpr expired] using
      first_applicable_observation emptyReport threshold price time unhealthy

-- The old price can recur after intermediate adverse reports. The
-- observation and compensation start are fixed by the first relapse.
theorem return_after_recovery (old recovery first : Report) (clock : Clock)
    (threshold : Nat) (laterReports : List Report)
    (later : old.epoch < recovery.epoch)
    (healthy : recovery.price ≤ threshold) (bounded : clock.mutation ≤ recovery.epoch)
    (step : first.epoch = recovery.epoch + 1) (unhealthy : threshold < first.price)
    (floorBound : clock.floor ≤ first.time first.epoch)
    (history : AdverseSuffix threshold first.epoch (first.time first.epoch) first laterReports)
    (samePrice :
      (observeHistory threshold (recovery :: first :: laterReports) recovery clock).1.price =
        old.price) :
    let (latest, next) := observeHistory threshold (recovery :: first :: laterReports) recovery clock
    let obs := adverse latest next threshold
    latest.price = old.price ∧ old.epoch < obs ∧ obs = first.epoch ∧
      auctionStart latest next obs = first.time first.epoch ∧
      (∀ now, elapsed latest next obs now = now - first.time first.epoch) := by
  obtain ⟨observation, start, age, _⟩ := continuous_relapse recovery first clock threshold
    laterReports healthy bounded step unhealthy floorBound history
  exact ⟨samePrice, by rw [observation]; omega, observation, start, age⟩

private def fixture : Context :=
  let first := record emptyReport 1 10
  let second := record first pricePrecision 15
  let latest := { record second pricePrecision 20 with restart := 20 }
  ⟨⟨11, 3, ⟨5, 5⟩, fun id => if id = 4 then ⟨17, 2, 4⟩ else ⟨0, 0, 0⟩⟩,
    5, 1, ⟨⟨5, 5⟩, maxPrice ⟨5, 5⟩ 12500, ⟨0, 0, 0, 0, 0⟩, [1]⟩,
    fun owner =>
      if owner = 17 then ⟨6, 14000, ⟨⟨7, 5⟩, pricePrecision, ⟨0, 1, 0, 20, 2⟩, [1, 3]⟩, false⟩
      else ⟨8, 20000, ⟨⟨7, 5⟩, pricePrecision, ⟨0, 0, 0, 0, 0⟩, []⟩, false⟩,
    8, latest, latest.price, 12500, 30, 100⟩

-- The same partial winner exhausts the cohort. Its standalone clock
-- inherits a lazy epoch tag, while the equality-healthy receiver restarts
-- at the merge and loses its old penalty record for that same report.
example :
    let merged := runClaim fixture 4 99
    let alone := runClaim (withoutSlot fixture 4) 4 17
    merged.feeFill = 1 ∧ merged.remaining = 0 ∧ merged.source.capital.commitment = 0 ∧
    merged.bidder = 17 ∧ merged.id = 6 ∧ alone.id = 9 ∧
    targetHealth merged.target = 14000 ∧ targetHealth alone.target = 14000 ∧
    adverse fixture.report alone.receiver.clock alone.receiver.threshold = 2 ∧
    auctionStart fixture.report alone.receiver.clock 2 = 15 ∧
    started fixture.report alone.receiver.clock 2 = 20 ∧
    adverse fixture.report merged.receiver.clock merged.receiver.threshold = 3 ∧
    started fixture.report merged.receiver.clock 3 = 30 ∧
    paid fixture.report merged.receiver.clock 3 = 0 ∧
    vested 3600 0 (elapsed fixture.report merged.receiver.clock 3 3629) = 3599 ∧
    vested 3600 0 (elapsed fixture.report merged.receiver.clock 3 3630) = 3600 := by
  decide

example :
    let out := (runClaim fixture 4 99).receiver
    vested 3600 0 (elapsed fixture.report out.clock 3 31) ≤
      vested 3600 0 (elapsed fixture.report
        (runClaim (withoutSlot fixture 4) 4 17).receiver.clock 2 31) := by
  dsimp only
  have win : Winning fixture 4 :=
    ⟨by decide, by decide, by decide, by decide, by decide, by decide,
      ⟨4, by decide⟩, rfl, rfl, Or.inl rfl⟩
  have history := CohortHistory.activateFresh (threshold := fixture.cohort.threshold)
    10 1 100 (by decide)
  have reached := (history.accept pricePrecision 15 (by decide)).accept pricePrecision 20 (by decide)
  have accepted : AcceptedReceiver fixture 4 := .accept
    { record (record emptyReport 1 10) pricePrecision 15 with restart := 20 }
    { fixture.owners 17 with leaf := { (fixture.owners 17).leaf with ancestors := [1] } }
    pricePrecision 20 rfl rfl (by decide) (by decide)
  have result := fresh_distress_same_winner win 99 17 20 31 3600
    (receiver := touch (fixture.owners 17).leaf) rfl reached (by decide)
    (by decide) accepted (by decide) (by decide) (by decide)
  obtain ⟨_, _, _, _, _, _, _, _, _, _, _, comparison, _⟩ := result
  exact comparison

-- A retired pointer is dropped before selecting the split branch. Zero
-- stored target is still interpreted as BPS, even for this first position.
example :
    let ctx := { fixture with owners := fun owner =>
      { fixture.owners owner with retired := true, target := 0 } }
    let (id, target, leaf) := readPosition (commitClaim ctx (fun _ => ctx.cohort) 4 99) 17
    id = 9 ∧ target = bps ∧ leaf.threshold = ctx.cohort.threshold := by
  decide

-- Read both committed accounts with a claimant that has its own live slot.
example :
    let index := fun id => if id = 5 then fixture.cohort else
      if id = 6 then (fixture.owners 17).leaf else (fixture.owners 99).leaf
    let merged := commitClaim fixture index 4 99
    let fresh := commitClaim (withoutSlot fixture 4) index 4 99
    let (mergedId, mergedTarget, mergedLeaf) := readPosition merged 17
    let (freshId, freshTarget, freshLeaf) := readPosition fresh 17
    mergedId = 6 ∧ mergedTarget = 14000 ∧ mergedLeaf.capital.rep = 12 ∧ mergedLeaf.capital.commitment = 10 ∧
    freshId = 9 ∧ freshTarget = 14000 ∧ freshLeaf.capital.rep = 5 ∧ freshLeaf.capital.commitment = 5 ∧
    adverse fixture.report mergedLeaf.clock mergedLeaf.threshold = 3 ∧
    adverse fixture.report freshLeaf.clock freshLeaf.threshold = 2 ∧
    merged.owners 99 = ⟨8, 20000⟩ ∧ fresh.owners 99 = ⟨8, 20000⟩ ∧
    (merged.index 8).capital.rep = 7 ∧ (merged.index 8).capital.commitment = 5 ∧ (fresh.index 8).capital.rep = 7 ∧ (fresh.index 8).capital.commitment = 5 ∧
    (merged.index 5).capital.rep = 0 ∧ (merged.index 5).capital.commitment = 0 ∧ (fresh.index 5).capital.rep = 0 ∧ (fresh.index 5).capital.commitment = 0 := by
  decide

-- Continuing distress keeps the timestamp-keyed penalty and receiver floor.
example :
    let ctx := { fixture with owners := fun _ =>
      ⟨6, 14000, ⟨⟨5, 5⟩, fixture.cohort.threshold, ⟨0, 0, 16, 15, 2⟩, [1]⟩, false⟩ }
    let out := (runClaim ctx 4 99).receiver
    adverse ctx.report out.clock out.threshold = 2 ∧
    auctionStart ctx.report out.clock 2 = 16 ∧ started ctx.report out.clock 2 = 20 ∧ elapsed ctx.report out.clock 2 30 = 14 ∧
    paid ctx.report out.clock 2 = 2 := by
  decide

-- At exact threshold equality the price masks distress both times. Only
-- the fresh merge stamps recovery, which matters at the next adverse report.
private def healthyFixture : Context :=
  let auction := { fixture.auction with perLot := ⟨10, 5⟩ }
  let cohort := { fixture.cohort with
    capital := auction.perLot
    threshold := maxPrice auction.perLot 12500
    ancestors := [3] }
  let owners := fun _ => ⟨6, 14000, ⟨⟨5, 5⟩, fixture.cohort.threshold, ⟨1, 1, 16, 15, 2⟩, []⟩, false⟩
  { fixture with
    auction, cohort, owners
    report := { fixture.report with price := 12 * pricePrecision / 10 }
    cachedPrice := 12 * pricePrecision / 10 }

example :
    let fresh := (runClaim healthyFixture 4 99).receiver
    let expired := (runClaim { healthyFixture with validUntil := 30 } 4 99).receiver
    let next := record healthyFixture.report (fresh.threshold + 1) 31
    fresh.threshold = healthyFixture.report.price ∧
    adverse healthyFixture.report fresh.clock fresh.threshold = 0 ∧
    adverse healthyFixture.report expired.clock expired.threshold = 0 ∧
    effective fresh.clock = 3 ∧ effective expired.clock = 1 ∧
    adverse next fresh.clock fresh.threshold = 4 ∧ adverse next expired.clock expired.threshold = 2 := by
  decide

-- Both claims take the last accepted lot after a quote expired during
-- imports. The cached price is above both resulting thresholds.
example :
    let epochZero : Clock := initialClock emptyReport
    let ctx := { fixture with
      report := sealReport (2 * pricePrecision) 30 30
      cachedPrice := 2 * pricePrecision
      validUntil := 30
      cohort := { fixture.cohort with clock := epochZero, ancestors := [] }
      owners := fun owner =>
        let slot := fixture.owners owner
        { slot with leaf := { slot.leaf with clock := epochZero, ancestors := [] } } }
    let merged := runClaim ctx 4 99
    let fresh := runClaim (withoutSlot ctx 4) 4 99
    ctx.report.epoch = 0 ∧ ctx.report.price = 0 ∧ ctx.report.price < ctx.cachedPrice ∧
    merged.feeFill = 1 ∧ fresh.feeFill = 1 ∧ merged.remaining = 0 ∧ fresh.remaining = 0 ∧
    merged.id = 6 ∧ fresh.id = 9 ∧
    merged.receiver.threshold < ctx.cachedPrice ∧ fresh.receiver.threshold < ctx.cachedPrice ∧
    merged.receiver.clock = epochZero ∧ fresh.receiver.clock = epochZero ∧
    adverse ctx.report merged.receiver.clock merged.receiver.threshold = 0 ∧
    adverse ctx.report fresh.receiver.clock fresh.receiver.threshold = 0 := by
  decide

-- The receiver and the claimant's distinct leaf share a parent tagged at
-- epoch 3. Touching the receiver pushes that tag onto the claimant's leaf.
example :
    let ctx := { fixture with owners := fun owner =>
      let slot := fixture.owners owner
      { slot with leaf := { slot.leaf with ancestors := [3] } } }
    let sibling := (ctx.owners 99).leaf
    let index := fun id => if id = 6 then (ctx.owners 17).leaf
      else if id = 8 then sibling else ctx.cohort
    let storage := commitClaim ctx index 4 99 [(6, 8)]
    let pushed := storage.index 8
    (index 8).clock.observed = 0 ∧ pushed.clock.observed = 3 ∧ pushed.ancestors = [] ∧
    (touch pushed).clock.observed = (touch sibling).clock.observed ∧
    pushed.capital.rep = sibling.capital.rep ∧ pushed.capital.commitment = sibling.capital.commitment := by
  decide

#print axioms sealed_prices
#print axioms accepted_prices
#print axioms merge_clock_on_source_domain
#print axioms push_preserves_normalized
#print axioms shared_push_preserves_normalized
#print axioms pushes_preserve_normalized
#print axioms recorded_bid_and_target
#print axioms permissionless
#print axioms source_frame
#print axioms standalone_frame
#print axioms merge_frame
#print axioms committed_position
#print axioms committed_fresh
#print axioms committed_merge
#print axioms merge_ignores_cohort_history
#print axioms settled_live
#print axioms inherits
#print axioms open_liquidation
#print axioms fresh_healthy
#print axioms fresh_healthy_next
#print axioms expired_healthy
#print axioms expired_seal_winner
#print axioms latest_healthy_receiver
#print axioms fresh_distress_same_winner
#print axioms first_applicable_observation
#print axioms first_import_observation
#print axioms return_after_recovery

end Inv10.CommittedClaim
