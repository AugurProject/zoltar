import Completion
import ServiceSource

namespace Inv09.Service

def numerator (rep multiplier : Nat) : Nat :=
  (rep * Source.serviceBps / multiplier) * Source.servicePrecision

def boundaryPrice (rep commitment multiplier : Nat) : Nat :=
  numerator rep multiplier / commitment

/-- Two successful floor mulDivs. The precision product uses wide arithmetic. -/
def checkedBoundaryPrice (rep commitment multiplier : Nat) : Option Nat :=
  if 0 < multiplier ∧ 0 < commitment ∧
      rep * Source.serviceBps / multiplier < Word.limit ∧
      boundaryPrice rep commitment multiplier < Word.limit then
    some (boundaryPrice rep commitment multiplier)
  else none

theorem checkedBoundaryPrice_value {rep commitment multiplier price : Nat}
    (ok : checkedBoundaryPrice rep commitment multiplier = some price) :
    price = boundaryPrice rep commitment multiplier := by
  unfold checkedBoundaryPrice at ok
  split at ok <;> simp_all

theorem lot_price {lots rep commitment multiplier : Nat}
    (positive : 0 < lots) (valid : 0 < multiplier)
    (exactLot : rep * Source.serviceBps % multiplier = 0) :
    boundaryPrice (lots * rep) (lots * commitment) multiplier =
      boundaryPrice rep commitment multiplier := by
  have exactProduct := Nat.mod_add_div (rep * Source.serviceBps) multiplier
  rw [exactLot, Nat.zero_add] at exactProduct
  have first : lots * rep * Source.serviceBps / multiplier =
      lots * (rep * Source.serviceBps / multiplier) := by
    calc
      _ = lots * (rep * Source.serviceBps) / multiplier := by rw [Nat.mul_assoc]
      _ = lots * (multiplier * (rep * Source.serviceBps / multiplier)) / multiplier :=
        congrArg (fun x => lots * x / multiplier) exactProduct.symm
      _ = _ := by
        rw [Nat.mul_comm multiplier, ← Nat.mul_assoc, Nat.mul_div_cancel _ valid]
  unfold boundaryPrice numerator
  rw [first, Nat.mul_assoc, Nat.mul_div_mul_left _ _ positive]

/-- At the input of Ready, identify the last economic writer of the live
    leaf. Paths that only change metadata carry the same certificate. -/
inductive WriterKey (multiplier : Nat) : Nat → Nat → Nat → Prop
  | priced {rep commitment price} :
      checkedBoundaryPrice rep commitment multiplier = some price →
      WriterKey multiplier rep commitment price
  | lots {count rep commitment price} :
      0 < count →
      rep * Source.serviceBps % multiplier = 0 →
      checkedBoundaryPrice rep commitment multiplier = some price →
      WriterKey multiplier (count * rep) (count * commitment) price

theorem WriterKey.canonical {multiplier rep commitment price : Nat}
    (key : WriterKey multiplier rep commitment price) :
    price = boundaryPrice rep commitment multiplier := by
  cases key with
  | priced ok => exact checkedBoundaryPrice_value ok
  | lots count exactLot ok =>
    have valid : 0 < multiplier := by
      unfold checkedBoundaryPrice at ok
      split at ok <;> simp_all
    rw [lot_price count valid exactLot]
    exact checkedBoundaryPrice_value ok

theorem remaining_lots {count filled perLot : Nat} (fits : filled ≤ count) :
    count * perLot - filled * perLot = (count - filled) * perLot := by
  have split : count = count - filled + filled := by omega
  calc
    _ = (count - filled + filled) * perLot - filled * perLot :=
      congrArg (fun n => n * perLot - filled * perLot) split
    _ = _ := by rw [Nat.add_mul, Nat.add_sub_cancel]

/-- Materialization uses the actual filled-lot products. The retained cohort
    keeps the same key as long as it still has a positive lot count. -/
theorem remaining_cohort_key {multiplier count filled rep commitment price : Nat}
    (stillLive : filled < count) (exactLot : rep * Source.serviceBps % multiplier = 0)
    (installed : checkedBoundaryPrice rep commitment multiplier = some price) :
    WriterKey multiplier (count * rep - filled * rep)
      (count * commitment - filled * commitment) price := by
  rw [remaining_lots (Nat.le_of_lt stillLive), remaining_lots (Nat.le_of_lt stillLive)]
  exact .lots (by omega) exactLot installed

theorem final_boundary_healthy {leaf : Leaf} {rep multiplier accepted newPrice : Nat}
    (key : WriterKey multiplier rep leaf.commitment leaf.price)
    (reduced : leaf.retainedCommitment ≤ leaf.commitment)
    (ok : checkedBoundaryPrice rep leaf.retainedCommitment multiplier = some newPrice)
    (healthy : accepted ≤ leaf.price) (nonzero : leaf.retainedCommitment ≠ 0) :
    accepted ≤ newPrice := by
  rw [key.canonical] at healthy
  rw [checkedBoundaryPrice_value ok]
  exact Nat.le_trans healthy (boundary_price_monotone (Nat.pos_of_ne_zero nonzero) reduced)

structure CohortRead (words : NodeWords) (price : Nat) (root : Option Tree) (value : Nat) where
  cursor : Nat
  fuel : Nat
  represented : match root with
    | none => cursor = 0
    | some tree => Represents words cursor tree
  returned : cursorQuery words price false fuel cursor 0 = some value
  ordered : rootOrdered root

theorem CohortRead.exactSum {words price root value}
    (read : CohortRead words price root value) :
    value = eligibleSum price false (rootLeaves root) := by
  rw [root_query_value read.represented read.returned, rootEligible_eq_sum price false read.ordered]

def liveLeaves (active current next : Option Tree) : List Leaf :=
  rootLeaves active ++ rootLeaves current ++ rootLeaves next

structure FullRead (words : NodeWords) (price : Nat) (active current next : Option Tree)
    (healthy : Nat) where
  a : Nat
  c : Nat
  n : Nat
  first : Nat
  activeRead : CohortRead words price active a
  currentRead : CohortRead words price current c
  nextRead : CohortRead words price next n
  firstTwo : Word.add a c = some first
  all : Word.add first n = some healthy

theorem FullRead.exactSum {words price active current next healthy}
    (read : FullRead words price active current next healthy) :
    healthy = eligibleSum price false (liveLeaves active current next) := by
  rw [checked_cohort_total read.firstTwo read.all, read.activeRead.exactSum,
    read.currentRead.exactSum, read.nextRead.exactSum]
  simp only [liveLeaves, eligibleSum_append]

inductive Status where
  | notRetiring | importsOpen | demandExceedsHealthy | earlierRequests | insufficientSpare | ready
  deriving DecidableEq

/-- Normal preview after the checked reads and subtraction. Demand is read
    by the ledger when calling retire, after any caller checkpoint. -/
def previewStatus (imports : Bool) (batch commitment healthy demand ahead key accepted
    reduction : Nat) : Status := by
  letI : Decidable (Source.demandBlocked healthy demand) := by
    unfold Source.demandBlocked
    infer_instance
  letI : Decidable (Source.earlierBlocked (healthy - demand) ahead) := by
    unfold Source.earlierBlocked
    infer_instance
  letI : Decidable (Source.reductionBlocked key accepted (healthy - demand - ahead) reduction) := by
    unfold Source.reductionBlocked
    infer_instance
  exact
    if batch = 0 ∨ commitment = 0 then .notRetiring
    else if imports then .importsOpen
    else if Source.demandBlocked healthy demand then .demandExceedsHealthy
    else if Source.earlierBlocked (healthy - demand) ahead then .earlierRequests
    else if Source.reductionBlocked key accepted (healthy - demand - ahead) reduction then
      .insufficientSpare
    else .ready

theorem ready_guards {imports batch commitment healthy demand ahead key accepted reduction}
    (ready : previewStatus imports batch commitment healthy demand ahead key accepted reduction =
      .ready) :
    ¬ Source.demandBlocked healthy demand ∧
    ¬ Source.earlierBlocked (healthy - demand) ahead ∧
    ¬ Source.reductionBlocked key accepted (healthy - demand - ahead) reduction := by
  unfold previewStatus at ready
  split at ready
  · contradiction
  split at ready
  · contradiction
  split at ready
  · contradiction
  split at ready
  · contradiction
  split at ready
  · contradiction
  exact ⟨by assumption, by assumption, by assumption⟩

def partialBoundary (leaf : Leaf) (price : Nat) : Leaf :=
  { leaf with commitment := leaf.retainedCommitment, retainedCommitment := 0, price := price }

/-- Membership is supplied by the tree boundary. The partial result records
    a normal final replacement with unchanged REP and the retained target. -/
inductive FinalTree (leaf : Leaf) (rep multiplier : Nat) (others after : List Leaf) : Prop
  | full : leaf.retainedCommitment = 0 → after.Perm others → FinalTree leaf rep multiplier others after
  | retained {price} :
      leaf.retainedCommitment ≠ 0 →
      checkedBoundaryPrice rep leaf.retainedCommitment multiplier = some price →
      after.Perm (partialBoundary leaf price :: others) →
      FinalTree leaf rep multiplier others after

/-- Successful service preserves full backing at the demand and price read
    by the ledger when calling retire. The service suffix writes neither. -/
theorem successful_service_preserves_demand
    {words active current next after others leaf rep multiplier}
    {imports batch healthy demand ahead accepted reduction}
    (read : FullRead words accepted active current next healthy)
    (listed : (liveLeaves active current next).Perm (leaf :: others))
    (key : accepted ≤ leaf.price → leaf.retainedCommitment ≠ 0 →
      WriterKey multiplier rep leaf.commitment leaf.price)
    (subtracted : Word.sub leaf.commitment leaf.retainedCommitment = some reduction)
    (ready : previewStatus imports batch leaf.commitment healthy demand ahead leaf.price accepted
      reduction = .ready)
    (final : FinalTree leaf rep multiplier others after) :
    demand ≤ eligibleSum accepted false after := by
  have ⟨reduced, reductionValue⟩ := Word.sub_value subtracted
  rw [read.exactSum, reductionValue] at ready
  have ⟨covers, earlier, readyReduction⟩ := ready_guards ready
  cases final with
  | full zero frame =>
    have served : after.Perm (if leaf.retainedCommitment = 0 then others else
      partialBoundary leaf leaf.price :: others) := by simpa [zero] using frame
    exact completion_preserves_demand listed served reduced
      (fun healthy _ => healthy) covers earlier readyReduction
  | @retained price nonzero priced frame =>
    have served : after.Perm (if leaf.retainedCommitment = 0 then others else
      partialBoundary leaf price :: others) := by simpa [nonzero] using frame
    exact completion_preserves_demand listed served reduced
      (fun healthy live => final_boundary_healthy (key healthy live) reduced priced healthy live)
      covers earlier readyReduction

end Inv09.Service
