import Trace

namespace Inv10.TreeClock.CohortClock
open Comparison CommittedClaim

-- Projection at the source's read after _touch and before _detach. Capital
-- and owner slots come from the claim storage projection.
def atTouch (ctx : Context) (report : Report) (taken : Row) : Context :=
  { ctx with
    report := report
    cohortId := taken.1.id
    cohort := ⟨ctx.cohort.capital, taken.1.price,
      { initialClock emptyReport with observed := taken.2 }, []⟩ }

theorem claim_history {ctx : Context} {key : Key} {tree root : Tree} {report : Report}
    {quotes : List Quote} {price time deadline : Nat} {path : List Bool}
    {taken : Row} {rest : Option Tree}
    (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price time deadline) (sealRoot price time deadline tree)
      quotes report root)
    (unique : UniqueRows root) (take : remove 0 path root = some (taken, rest))
    (identity : taken.1.id = key.id) :
    let actual := atTouch ctx report taken
    let (r, c, _) := canonicalCohort actual.cohort.threshold price time deadline quotes
    actual.report = r ∧ (touch actual.cohort).clock = c := by
  have represented := detach_correspondence imported ordered steps unique take identity
  simp only [atTouch, touch, List.foldl_nil]
  obtain keyRead : taken.1 = key := by
    revert represented
    cases canonicalCohort key.price price time deadline quotes
    exact fun h => h.2.1
  rw [keyRead]
  generalize canon : canonicalCohort key.price price time deadline quotes = result at represented ⊢
  obtain ⟨r, c, t⟩ := result
  exact ⟨represented.1, represented.2.2⟩

theorem standalone_from_trace {ctx : Context} {key : Key} {tree root : Tree} {report : Report}
    {quotes : List Quote} {price time deadline : Nat} {path : List Bool}
    {taken : Row} {rest : Option Tree}
    (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price time deadline) (sealRoot price time deadline tree)
      quotes report root)
    (orderedQuotes : Ordered time quotes)
    (unique : UniqueRows root) (take : remove 0 path root = some (taken, rest))
    (identity : taken.1.id = key.id) (bidId caller : Nat)
    (empty : settle (ctx.owners (ctx.auction.bids bidId).bidder) = none)
    (unhealthy : taken.1.price < report.price) :
    let actual := atTouch ctx report taken
    let claim := runClaim actual bidId caller
    let obs := adverse report claim.receiver.clock claim.receiver.threshold
    obs = effective (touch actual.cohort).clock + 1 ∧ obs ≠ 0 ∧ obs ≤ report.epoch := by
  apply canonical_standalone_observation (atTouch ctx report taken) bidId caller
    price time deadline quotes orderedQuotes empty unhealthy
  let actual := atTouch ctx report taken
  let canonical := canonicalCohort actual.cohort.threshold price time deadline quotes
  have represented : actual.report = canonical.1 ∧ (touch actual.cohort).clock = canonical.2.1 :=
    claim_history (ctx := ctx) imported ordered steps unique take identity
  change (let (r, c, _) := canonical
    eraseRestart actual.report = eraseRestart r ∧ (touch actual.cohort).clock = c)
  generalize h : canonical = result at represented ⊢
  obtain ⟨r, c, t⟩ := result
  exact ⟨congrArg eraseRestart represented.1, represented.2⟩

-- Same-batch receiver. The source removal used to derive the history read
-- is exactly the removal used to frame the receiver after source rekeying.
theorem merge_from_trace {ctx : Context} {key : Key} {tree root rekeyed : Tree}
    {report : Report} {quotes : List Quote} {price time deadline bidId caller : Nat}
    {sourcePath receiverPath : List Bool} {taken receiverTaken : Row}
    {rest receiverRest : Option Tree} {receiver : Leaf}
    (imported : Imports key tree) (ordered : PriceOrdered tree)
    (steps : Steps key (sealReport price time deadline) (sealRoot price time deadline tree)
      quotes report root)
    (unique : UniqueRows root)
    (take : remove 0 sourcePath root = some (taken, rest))
    (identity : taken.1.id = key.id)
    (live : settle (ctx.owners (ctx.auction.bids bidId).bidder) = some receiver)
    (before : receiverRow ctx bidId receiver ∈ rows 0 root)
    (distinct : (receiverRow ctx bidId receiver).1.id ≠ taken.1.id)
    (rekey : putBack taken taken.1.price
      (decide (0 < (runClaim (atTouch ctx report taken) bidId caller).remaining)) rest = some rekeyed)
    (takeReceiver : remove 0 receiverPath rekeyed = some (receiverTaken, receiverRest))
    (receiverId : receiverTaken.1.id = (receiverRow ctx bidId receiver).1.id) :
    let actual := atTouch ctx report taken
    let claim := runClaim actual bidId caller
    let (result, clock) := finishMerge actual receiverTaken.1.id receiver receiverTaken.2
      claim.receiver.threshold receiverRest
    (let (r, c, _) := canonicalCohort actual.cohort.threshold price time deadline quotes
     actual.report = r ∧ (touch actual.cohort).clock = c) ∧
    receiverTaken.2 = receiver.clock.observed ∧
    (⟨claim.receiver.threshold, claim.id⟩, claim.receiver.clock.observed) ∈ rows 0 result ∧
    clock = claim.receiver.clock ∧
    max claim.receiver.clock.observed clock.mutation = effective claim.receiver.clock := by
  exact ⟨claim_history imported ordered steps unique take identity,
    committed_receiving_epoch (ctx := atTouch ctx report taken)
      live unique before rfl distinct take rekey takeReceiver receiverId⟩

#print axioms claim_history
#print axioms standalone_from_trace
#print axioms merge_from_trace

end Inv10.TreeClock.CohortClock
