import ClaimComparison

namespace Inv10.ClaimComparison
open Comparison CommittedClaim ClaimSettlement TreeClock TreeClock.CohortClock
set_option maxRecDepth 4096

private def multiplier := 20000
private def ceilRatio (n d : Nat) := (n + d - 1) / d
private def uncertaintyScale := 100
private def uncertainty := 1
private def conservativePrice (canonical : Nat) :=
  ceilRatio (canonical * uncertaintyScale) (uncertaintyScale - uncertainty)
private def liquidationPrice (canonical : Nat) :=
  canonical * uncertaintyScale / (uncertaintyScale + uncertainty)
private def closingQuote := 101 * pricePrecision / 100
private def closePrice := conservativePrice closingQuote
private def grid := multiplier / Nat.gcd multiplier bps
private def perLot : Capital :=
  let base := ceilRatio (1000 * closePrice) pricePrecision
  let scaled := ceilRatio (base * multiplier) bps
  ⟨ceilRatio scaled grid * grid, 1000⟩

private def receiverCapital : Capital := ⟨4400, 2000⟩
private def cohortKey : Key := ⟨maxPrice perLot multiplier, 2⟩
private def receiverKey : Key := ⟨maxPrice receiverCapital multiplier, 1⟩
private def sealPrice := liquidationPrice closingQuote
private def adversePrice := liquidationPrice (1111 * pricePrecision / 1000)
private def healthyPrice := liquidationPrice closingQuote
private def sealed := sealReport sealPrice 1000100 1000225
private def quote (price : Nat) : Quote := ⟨price, 1000250, 1000225⟩
private def blank : Leaf := ⟨⟨0, 0⟩, 0, initialClock emptyReport, []⟩
private def receiver : Leaf := ⟨receiverCapital, receiverKey.price, ⟨1, 0, 0, 0, 0⟩, [2]⟩
private def cohort : Leaf := ⟨perLot, cohortKey.price, observe sealed (initialClock emptyReport) cohortKey.price, []⟩

private def checkpoint (price : Nat) (existing : Leaf := receiver) : State :=
  { context :=
      { auction := ⟨9, 1, perLot, fun id => if id = 1 then ⟨7, 0, 2⟩ else ⟨0, 0, 0⟩⟩
        cohortId := 2
        remaining := 1
        cohort := cohort
        owners := fun bidder => ⟨if bidder = 7 then 1 else 0, 0, blank, false⟩
        lastId := 2
        report := accepted sealed (quote price)
        cachedPrice := price
        multiplier := multiplier
        now := 1000300
        validUntil := 1000400 }
    index := fun id => if id = 1 then existing else if id = 2 then cohort else blank
    penalties := fun _ => ⟨0, 0⟩
    claimed := fun _ => false
    unclaimed := fun bidder => if bidder = 7 then 1 else 0 }

private theorem winning (price : Nat) (existing : Leaf := receiver) :
    Winning (context (checkpoint price existing)) 1 := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, rfl, Or.inl rfl⟩
  · exact (by decide : 7 ≠ 0)
  · exact (by decide : 0 < 1)
  · exact Nat.le_refl 1
  · exact (by decide +kernel : 0 < perLot.rep)
  · exact (by decide : 0 < 1000)
  · exact (by decide : 0 < 20000)
  · exact (by decide +kernel : multiplier ∣ perLot.rep * bps)
  · change perLot = lots 1 perLot
    simp only [lots, Nat.one_mul]

private def imported := insert (cohortKey, 0) (some (.leaf receiverKey 0))
private def root : Tree := .branch 1 (.leaf cohortKey 0) (.leaf receiverKey 2)

private theorem unique : UniqueRows root := by
  intro a b ha hb same
  change a ∈ [(cohortKey, 1), (receiverKey, 2)] at ha
  change b ∈ [(cohortKey, 1), (receiverKey, 2)] at hb
  simp only [List.mem_cons, List.not_mem_nil, or_false] at ha hb
  rcases ha with rfl | rfl <;> rcases hb with rfl | rfl <;> first | rfl | contradiction

private theorem traced :
    CohortHistory cohortKey.price (eraseRestart (context (checkpoint adversePrice)).report) cohort.clock 1000250 := by
  have steps : Steps cohortKey sealed (sealRoot sealPrice 1000100 1000225 imported)
      [quote adversePrice] (accepted sealed (quote adversePrice)) root :=
    Steps.accept (quote adversePrice) (by exact ⟨trivial, trivial, by decide +kernel⟩) Steps.done
  exact history_at_checkpoint (s := checkpoint adversePrice) (key := cohortKey) (path := [false])
    (.install (some (.leaf receiverKey 0))) ⟨trivial, trivial, by decide +kernel⟩
    steps ⟨by decide +kernel, trivial⟩ unique rfl rfl rfl

private theorem acceptedReceiver : AcceptedReceiver (context (checkpoint adversePrice)) 1 := by
  let prior := { sealed with restart := 1000250 }
  let slot : Slot := ⟨1, 0, { receiver with ancestors := [] }, false⟩
  exact .accept prior slot adversePrice 1000250 rfl rfl (by decide +kernel) (by decide +kernel)

theorem fresh_claim_fixture :
    let s := checkpoint adversePrice
    let actual := claimOne s 1 11
    let alone := claimOne (bidderAlone s 1) 1 11
    actual.1 = 1 ∧ alone.1 = 3 ∧ readOwner actual.2 7 = ⟨2, 1000300, 1000300, 0, 0⟩ ∧
    vested 6442 0 (readAt actual.2 7 1000600 (by decide +kernel)).elapsed ≤
      vested 6442 0 (readAt alone.2 7 1000600 (by decide +kernel)).elapsed ∧
    readOwner alone.2 7 = ⟨2, 1000250, 1000250, 50, 0⟩ := by
  have checked := matched_claim_reads (caller := 11) (winning adversePrice) rfl
    (receiver := touch (indexedLeaf (checkpoint adversePrice) 1)) rfl
    traced (by decide +kernel) (by decide +kernel) acceptedReceiver rfl (by decide +kernel) (by decide +kernel) (by decide +kernel) rfl
  exact ⟨checked.1, checked.2.1, checked.2.2.2.1,
    (checked.2.2.2.2.2.2.2.2 _ _ (by decide +kernel)).2.2, rfl⟩

theorem fresh_reward_fixture :
    let post := (claimOne (checkpoint adversePrice) 1 11).2
    takeRewardBudget 6442 (readOwner post 7).paid (readOwner post 7).elapsed = 0 ∧
    takeRewardBudget 6442 (readAt post 7 1003899 (by decide +kernel)).paid (readAt post 7 1003899 (by decide +kernel)).elapsed < 6442 ∧
    takeRewardBudget 6442 (readAt post 7 1003900 (by decide +kernel)).paid (readAt post 7 1003900 (by decide +kernel)).elapsed = 6442 := by
  have reward := fresh_read_reward fresh_claim_fixture.2.2.1 (by decide : 2 ≠ 0) 6442
  exact ⟨reward.1, reward.2.1 3599 (by decide +kernel) (by decide +kernel), reward.2.2⟩

private def unhealthyReceiver : Leaf :=
  let capital : Capital := ⟨3980, 2000⟩
  ⟨capital, maxPrice capital multiplier, initialClock emptyReport, []⟩

theorem healthy_claim_fixture :
    let s := checkpoint healthyPrice unhealthyReceiver
    let result := claimOne s 1 11
    readOwner s 7 = ⟨1, 1000100, 1000250, 200, 0⟩ ∧ result.1 = 1 ∧
    effective (result.2.index result.1).clock = 2 ∧
    (readOwner result.2 7).observation = 0 ∧ (readOwner result.2 7).elapsed = 0 ∧
    takeRewardBudget 6022 (readOwner result.2 7).paid (readOwner result.2 7).elapsed = 0 := by
  let s := checkpoint healthyPrice unhealthyReceiver
  have win := winning healthyPrice unhealthyReceiver
  have checked := healthy_claim_read (caller := 11) win rfl
    (receiver := touch (indexedLeaf s 1)) rfl (by decide +kernel) (by decide +kernel) (by decide +kernel)
  have writes := first_claim_writes (caller := 11) win rfl
  have index : (claimOne s 1 11).2.index (claimOne s 1 11).1 = (runClaim (context s) 1 11).receiver :=
    writes.2.2.2.2.2.2.1
  have stamp : effective ((claimOne s 1 11).2.index (claimOne s 1 11).1).clock = 2 := by
    rw [index]
    exact checked.2.1
  exact ⟨rfl, checked.1, stamp, checked.2.2.1, checked.2.2.2.2.2, rfl⟩

private def recoveryQuote : Quote := ⟨healthyPrice, 1000410, 1000400⟩
private def relapseQuote : Quote := ⟨adversePrice, 1000420, 1000500⟩
private def recovery := accepted (checkpoint adversePrice).context.report recoveryQuote
private def relapse := accepted recovery relapseQuote

private def later : State :=
  let (id, post) := claimOne (checkpoint adversePrice) 1 11
  let leaf := post.index id
  let clock := observe relapse (observe recovery leaf.clock leaf.threshold) leaf.threshold
  { post with
    context := { post.context with
      report := relapse
      now := 1000450
      cachedPrice := adversePrice
      validUntil := 1000520 }
    index := writeKey post.index id { leaf with clock } }

theorem same_price_relapse_fixture :
    (later.context.owners 7).id = (claimOne (checkpoint adversePrice) 1 11).1 ∧
    (readOwner later 7).observation = 4 ∧
    (readOwner later 7).auctionStart = 1000420 ∧ (readOwner later 7).elapsed = 30 := by
  have checked := same_price_relapse_read (caller := 11) (later := later)
    (winning adversePrice) rfl recoveryQuote relapseQuote []
    ⟨by decide +kernel, by decide +kernel, trivial⟩
    (by simp; decide +kernel)
    (by decide +kernel) (by decide +kernel) (by decide +kernel) (by decide +kernel)
    (by simp) ⟨rfl, rfl, rfl⟩ rfl
  exact ⟨rfl, checked.2.2.2.1, checked.2.2.2.2.1, checked.2.2.2.2.2.2⟩

-- Check the unsatisfied premise on the partially applied public entry point.
example : True := by
  have read := readAt (checkpoint adversePrice) 7 1000299
  guard_hyp read : (checkpoint adversePrice).context.now ≤ 1000299 → LiquidationRead
  fail_if_success have _ := read (by decide +kernel)
  trivial

example : True := by
  have reversed := same_price_relapse_read (caller := 11) (later := later)
    (winning adversePrice) rfl relapseQuote recoveryQuote []
  guard_hyp reversed : Ordered (checkpoint adversePrice).context.now [relapseQuote, recoveryQuote] → _
  fail_if_success have _ := reversed (by decide +kernel)
  trivial

example : True := by
  let early := { later with context := { later.context with now := 1000419 } }
  have read := same_price_relapse_read (caller := 11) (later := early)
    (winning adversePrice) rfl recoveryQuote relapseQuote []
    ⟨by decide +kernel, by decide +kernel, trivial⟩
  guard_hyp read : (∀ q ∈ [recoveryQuote, relapseQuote], q.time ≤ early.context.now) → _
  fail_if_success have _ := read (by simp [early]; decide +kernel)
  trivial

theorem rejected_timing_fixture :
    ¬ ((checkpoint adversePrice).context.now ≤ 1000299) ∧
    ¬ Ordered (checkpoint adversePrice).context.now (relapseQuote :: recoveryQuote :: []) ∧
    ¬ (∀ q ∈ [recoveryQuote, relapseQuote], q.time ≤ 1000419) := by
  refine ⟨by decide +kernel, ?_, ?_⟩
  · intro order
    exact (by decide +kernel : ¬ relapseQuote.time ≤ recoveryQuote.time) order.2.1
  · intro through
    exact (by decide +kernel : ¬ relapseQuote.time ≤ 1000419) (through relapseQuote (by simp))

-- Use the receiver's full principal only for a budget under the additional
-- premise that cure leaves that principal in place. The comparison above
-- evaluated both clocks at an equal principal.
theorem distinct_principal_fixture :
    let actual := claimOne (checkpoint adversePrice) 1 11
    let alone := claimOne (bidderAlone (checkpoint adversePrice) 1) 1 11
    let mergedRead := readAt actual.2 7 1000600 (by decide +kernel)
    let aloneRead := readAt alone.2 7 1000600 (by decide +kernel)
    mergedRead.elapsed = 300 ∧ aloneRead.elapsed = 350 ∧
    takeRewardBudget (actual.2.index actual.1).capital.rep mergedRead.paid mergedRead.elapsed = 536 ∧
    takeRewardBudget (alone.2.index alone.1).capital.rep aloneRead.paid aloneRead.elapsed = 198 := by
  decide +kernel

#print axioms winning
#print axioms unique
#print axioms traced
#print axioms acceptedReceiver
#print axioms fresh_claim_fixture
#print axioms healthy_claim_fixture
#print axioms fresh_reward_fixture
#print axioms same_price_relapse_fixture
#print axioms rejected_timing_fixture
#print axioms distinct_principal_fixture
end Inv10.ClaimComparison
