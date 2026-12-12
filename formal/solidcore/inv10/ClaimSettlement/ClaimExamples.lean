import PublicClaim

namespace Inv10.ClaimSettlement
open Comparison CommittedClaim TreeClock TreeClock.CohortClock

private def multiplier := 20000
private def ceilRatio (n d : Nat) := (n + d - 1) / d
private def repairPrice := ceilRatio (101 * pricePrecision) 99
private def grid := multiplier / Nat.gcd multiplier bps
private def lotFloor :=
  let base := ceilRatio (1000 * repairPrice) pricePrecision
  let scaled := ceilRatio (base * multiplier) bps
  let required := ceilRatio (scaled * bps) bps
  ceilRatio required grid * grid
private def perLot : Capital := ⟨lotFloor, 1000⟩
private def beforeTakeover : Capital := ⟨7200, 7200⟩
private def receiverCapital : Capital := ⟨7100, 5315⟩
private def receiverKey : Key := ⟨maxPrice receiverCapital multiplier, 1⟩
private def cohortKey : Key := ⟨maxPrice perLot multiplier, 2⟩
private def repairKey : Key := ⟨2 * pricePrecision, 3⟩
private def firstReport := sealReport pricePrecision 1000100 1000225
private def latest := acceptOperatingReport firstReport (2 * pricePrecision) 1000250 1000225
private def emptyLeaf : Leaf := ⟨⟨0, 0⟩, 0, initialClock emptyReport, []⟩
private def receiver : Leaf := ⟨receiverCapital, receiverKey.price, initialClock emptyReport, []⟩
private def repairReceiver : Leaf :=
  ⟨⟨7540, 1885⟩, repairKey.price, ⟨2, 1, 0, 0, 0⟩, []⟩
private def cohort : Leaf := ⟨perLot, cohortKey.price,
  observe firstReport (initialClock emptyReport) cohortKey.price, []⟩

private def base : State :=
  { context :=
      { auction := ⟨9, 1, perLot, fun id => if id = 1 then ⟨7, 0, 2⟩ else ⟨0, 0, 0⟩⟩
        cohortId := 2
        remaining := 1
        cohort := cohort
        owners := fun bidder => ⟨if bidder = 7 then 1 else if bidder = 8 then 3 else 0, 0, emptyLeaf, false⟩
        lastId := 3
        report := latest
        cachedPrice := 2 * pricePrecision
        multiplier := multiplier
        now := 1000300
        validUntil := 1000400 }
    index := fun id => if id = 1 then receiver else if id = 2 then cohort else if id = 3 then repairReceiver else emptyLeaf
    penalties := fun _ => ⟨0, 0⟩
    claimed := fun _ => false
    unclaimed := fun bidder => if bidder = 7 then 1 else 0 }

-- With a one-percent uncertainty and a raw quote of 1.01 PRICE_PRECISION,
-- liquidation price is PRICE_PRECISION. At time 1000200 and zero cure spare,
-- the partial takeover pays 100 REP and leaves a still-adverse 5315 commitment.
private def full : Nat := beforeTakeover.commitment - maxPrice ⟨beforeTakeover.rep - 200, repairPrice⟩ multiplier
private def reward : Nat := takeRewardBudget beforeTakeover.rep 0 100 * 1885 / full
private def pre : State :=
  let initial := { base with
    context := { base.context with report := firstReport, now := 1000200, cachedPrice := pricePrecision, validUntil := 1000225 }
    index := writeKey base.index 1
      { receiver with capital := beforeTakeover, threshold := maxPrice beforeTakeover multiplier } }
  let written := recordTakeoverReward initial receiverKey.id 1 reward
  { base with penalties := written.penalties }

private def preRoot : Tree :=
  .branch 0 (.leaf receiverKey 0) (.branch 0 (.leaf cohortKey 1) (.leaf repairKey 2))

private def rekeyed : Tree := .branch 0 (.leaf receiverKey 0) (.leaf repairKey 2)

theorem prior_partial_takeover :
    grid = 2 ∧ lotFloor = 2042 ∧ takeRewardBudget beforeTakeover.rep 0 100 = 200 ∧ full = 3770 ∧ reward = 100 ∧
    beforeTakeover.rep - reward = receiverCapital.rep ∧
    beforeTakeover.commitment - 1885 = receiverCapital.commitment ∧
    maxPrice beforeTakeover multiplier < firstReport.price ∧ receiverKey.price < firstReport.price ∧
    7440 + reward = repairReceiver.capital.rep ∧
    maxPrice repairReceiver.capital multiplier = repairKey.price := by
  decide +kernel

theorem distinct_represented_stamps :
    remove 0 [true, false] preRoot = some ((cohortKey, 1), some rekeyed) ∧
    remove 0 [false] rekeyed = some ((receiverKey, 0), some (.leaf repairKey 2)) ∧
    (touch (context pre).cohort).clock.observed = 1 ∧
    (touch (indexedLeaf pre 1)).clock.observed = 0 := by
  exact ⟨rfl, rfl, rfl, rfl⟩

private def oldKey : Key := ⟨maxPrice beforeTakeover multiplier, 1⟩
private def imported := insert (cohortKey, 0) (some (.leaf oldKey 0))
private def quote : Quote := ⟨2 * pricePrecision, 1000250, 1000225⟩

private theorem root_unique : UniqueRows preRoot := by
  intro a b ha hb same
  change a ∈ [(receiverKey, 0), (cohortKey, 1), (repairKey, 2)] at ha
  change b ∈ [(receiverKey, 0), (cohortKey, 1), (repairKey, 2)] at hb
  simp only [List.mem_cons, List.not_mem_nil, or_false] at ha hb
  rcases ha with rfl | rfl | rfl <;> rcases hb with rfl | rfl | rfl <;> first | rfl | contradiction

theorem cohort_trace_fixture :
    let canonical := canonicalCohort cohortKey.price pricePrecision 1000100 1000225 [quote]
    (context pre).report = canonical.1 ∧ (touch (context pre).cohort).clock = canonical.2.1 := by
  have steps : Steps cohortKey firstReport
      (sealRoot pricePrecision 1000100 1000225 imported) [quote] latest preRoot := by
    apply Steps.edit (next := .branch 0 (.leaf receiverKey 0) (.leaf cohortKey 1))
    · exact Edit.other (path := [false]) (taken := (oldKey, 0)) (rest := some (.leaf cohortKey 1))
        (price := receiverKey.price) (keep := true) rfl (by decide) rfl
    apply Steps.edit (next := insert (repairKey, 1) (some (.branch 0 (.leaf receiverKey 0) (.leaf cohortKey 1))))
    · exact Edit.insert (by decide)
    exact Steps.accept quote ⟨trivial, ⟨trivial, trivial, by decide⟩, by decide⟩ Steps.done
  exact claim_history (key := cohortKey) (ctx := context pre) (path := [true, false]) (rest := some rekeyed)
    (.install (some (.leaf oldKey 0))) ⟨trivial, trivial, by decide⟩ steps root_unique rfl rfl

theorem winning_fixture : Winning (context pre) 1 := by
  refine ⟨by decide, by decide, by decide, by decide, by decide, by decide,
    ⟨1021, rfl⟩, rfl, rfl, Or.inl rfl⟩

theorem open_fixture_via_writes :
    let (id, post) := claimOne pre 1 11
    id = 1 ∧ id ≠ 2 ∧ (readOwner pre 7).observation ≠ 0 ∧
    readOwner post 7 = readOwner pre 7 ∧ post.penalties id = pre.penalties id :=
  open_receiver (caller := 11) winning_fixture rfl
    (receiver := touch (indexedLeaf pre 1)) rfl (by decide) (by decide) (by decide) (by decide)

theorem reinserted_fixture :
    let (id, post) := claimOne pre 1 11
    let leaf := post.index id
    let (tree, clock) := finishMerge (context pre) 1 (touch (indexedLeaf pre 1)) 0
      leaf.threshold (some (.leaf repairKey 2))
    (⟨leaf.threshold, id⟩, leaf.clock.observed) ∈ rows 0 tree ∧ clock = leaf.clock := by
  exact (represented_receiver_write (caller := 11) winning_fixture rfl
    (receiver := touch (indexedLeaf pre 1)) rfl root_unique (by decide)
    (sourceId := rfl) (by decide) (sourcePath := [true, false]) (receiverPath := [false])
    distinct_represented_stamps.1 rfl distinct_represented_stamps.2.1 rfl).2

theorem paid_fixture :
    let (ids, post) := claimBatch pre 11 [1, 1]
    ids = [1, 1] ∧ post.claimed 1 = true ∧ post.unclaimed 7 = 0 ∧
    post.context.remaining = 0 ∧ (post.context.owners 7).id = 1 ∧
    (post.context.owners 11).id = 0 ∧
    (post.index 1).capital.rep = 9142 ∧ (post.index 1).capital.commitment = 6315 ∧
    pre.penalties 1 = ⟨1000100, 100⟩ ∧ post.penalties 1 = ⟨1000100, 100⟩ ∧
    readOwner pre 7 = ⟨1, 1000100, 1000250, 200, 100⟩ ∧
    readOwner post 7 = ⟨1, 1000100, 1000250, 200, 100⟩ ∧
    takeRewardBudget (post.index 1).capital.rep (readOwner post 7).paid (readOwner post 7).elapsed = 413 := by
  decide +kernel

theorem standalone_fixture :
    let s := { pre with context := { pre.context with owners := fun bidder => ⟨if bidder = 8 then 3 else if bidder = 10 then 1 else 0, 0, emptyLeaf, false⟩ } }
    let (ids, post) := claimBatch s 11 [1, 1]
    ids = [4, 4] ∧ post.context.remaining = 0 ∧ (post.context.owners 7).id = 4 ∧
    (post.index 4).capital.rep = 2042 ∧ (post.index 4).capital.commitment = 1000 ∧
    readOwner post 7 = ⟨2, 1000250, 1000250, 50, 0⟩ := by
  decide +kernel

#print axioms root_unique
#print axioms cohort_trace_fixture
#print axioms prior_partial_takeover
#print axioms distinct_represented_stamps
#print axioms winning_fixture
#print axioms open_fixture_via_writes
#print axioms reinserted_fixture
#print axioms paid_fixture
#print axioms standalone_fixture

end Inv10.ClaimSettlement
