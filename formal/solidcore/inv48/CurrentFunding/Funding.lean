import Inv48Minimum
import SourceConstants

namespace Inv48.CurrentFunding

def liquidationPrice (price uncertainty : Nat) : Nat :=
  price * percentagePrecision / (percentagePrecision + uncertainty)

structure QuoteInputs where
  collateralFloor : Nat
  repMinimum : Nat
  price : Nat
  uncertainty : Nat
  supplied : Nat

def QuoteInputs.rep (q : QuoteInputs) : Nat :=
  Inv03.ceilQuot (q.supplied * q.price) scale

/-- Conditions necessary at normal return of the quote. Other quote guards
    (including halt, bounty and fee arithmetic) are abstracted by quoteTail. -/
structure QuoteSuccess (q : QuoteInputs) : Prop where
  priceWord : q.price < 2^256
  nonzero : q.price ≠ 0
  uncertainty : q.uncertainty < percentagePrecision
  liquidation : liquidationPrice q.price q.uncertainty ≠ 0
  minimum : Inv48.minimum q.collateralFloor q.repMinimum q.price ≤ q.supplied
  collateralWord : q.supplied < 2^128
  repWord : q.rep < 2^128

theorem successfulPriceDomain (q : QuoteInputs) (ok : QuoteSuccess q) :
    0 < q.price ∧ q.price < 2^256 ∧ q.uncertainty < percentagePrecision ∧
      percentagePrecision + q.uncertainty ≤ q.price * percentagePrecision := by
  refine ⟨Nat.pos_of_ne_zero ok.nonzero, ok.priceWord, ok.uncertainty, ?_⟩
  have positive := Nat.pos_of_ne_zero ok.liquidation
  unfold liquidationPrice at positive
  have lower := (Nat.le_div_iff_mul_le (by unfold percentagePrecision; omega)).mp positive
  simpa using lower

theorem successfulFundingProductBound (q : QuoteInputs) (ok : QuoteSuccess q) :
    q.supplied * q.price ≤ (2^128 - 1) * scale := by
  apply (Inv48.initialRep q.supplied q.price _).mp
  change q.rep ≤ 2^128 - 1
  exact Nat.le_pred_of_lt ok.repWord

inductive Route where
  | plain
  | operations

/-- Opaque obligations for the omitted statements, including external calls.
    The REP result is indexed by the exact call operands. -/
structure Environment where
  publicPrefix : Route → Prop
  sharedPrefix : Prop
  quoteTail : Prop
  collateralPulled : Prop
  transferFromReturnsTrue : Nat → Nat → Nat → Nat → Prop
  escrowStarted : Prop
  publicSuffix : Route → Prop
  sponsor : Nat
  repToken : Nat
  escrow : Nat

inductive FundingEvent where
  | helperEntry (sponsor collateral rep : Nat)
  | repTransferFrom (token sender recipient amount : Nat)

def quoteAmounts (q : QuoteInputs) : Nat × Nat :=
  (q.supplied, q.rep)

/-- The private helper records its arguments at entry and uses the REP
    parameter unchanged as the third operand of transferFrom. -/
inductive EscrowSuccess (env : Environment) (collateral rep : Nat) :
    List FundingEvent → Prop where
  | run :
      env.collateralPulled →
      env.transferFromReturnsTrue env.repToken env.sponsor env.escrow rep →
      env.escrowStarted →
      EscrowSuccess env collateral rep [
        .helperEntry env.sponsor collateral rep,
        .repTransferFrom env.repToken env.sponsor env.escrow rep]

/-- Both public entry points pass the same two quote inputs to the shared
    request. Operation validation, storage and refunds are route-specific. -/
inductive Success (env : Environment) (q : QuoteInputs) (route : Route) :
    List FundingEvent → Prop where
  | run {events} :
      env.publicPrefix route → env.sharedPrefix → QuoteSuccess q → env.quoteTail →
      EscrowSuccess env (quoteAmounts q).1 (quoteAmounts q).2 events →
      env.publicSuffix route → Success env q route events

theorem successfulFunding {env : Environment} {q : QuoteInputs}
    {route : Route} {events : List FundingEvent} (run : Success env q route events) :
    events =
      [.helperEntry env.sponsor q.supplied (Inv03.ceilQuot (q.supplied * q.price) scale),
       .repTransferFrom env.repToken env.sponsor env.escrow
         (Inv03.ceilQuot (q.supplied * q.price) scale)] ∧
    q.repMinimum ≤ Inv03.ceilQuot (q.supplied * q.price) scale := by
  have ok : QuoteSuccess q := by cases run <;> assumption
  have backing := ((Inv48.sufficient _ _ _ _ (Nat.pos_of_ne_zero ok.nonzero)).mp ok.minimum).2
  have funded : q.repMinimum ≤ q.rep := by
    have least := (Inv48.initialRep q.supplied q.price q.rep).mp (by
      unfold QuoteInputs.rep scale
      exact Nat.le_refl _)
    have scaled := Nat.le_trans backing least
    apply Nat.le_of_mul_le_mul_right scaled (by decide)
  refine ⟨?_, funded⟩
  cases run with
  | run _ _ _ _ escrow _ => cases escrow; rfl

theorem successfulMinimumMonotone (low high : QuoteInputs)
    (lowOK : QuoteSuccess low) (_highOK : QuoteSuccess high)
    (sameCollateral : low.collateralFloor = high.collateralFloor)
    (sameRep : low.repMinimum = high.repMinimum) (rise : low.price ≤ high.price) :
    Inv48.minimum high.collateralFloor high.repMinimum high.price ≤
      Inv48.minimum low.collateralFloor low.repMinimum low.price := by
  rw [← sameCollateral, ← sameRep]
  exact Inv48.monotonePrice _ _ _ _ (successfulPriceDomain low lowOK).1
    rise

/-- At the smallest positive raw price, any positive uncertainty makes the
    rounded liquidation price zero, so the public quote cannot succeed. -/
theorem one_raw_price_excluded (q : QuoteInputs) (one : q.price = 1)
    (positive : 0 < q.uncertainty) : ¬ QuoteSuccess q := by
  intro success
  have bound := (successfulPriceDomain q success).2.2.2
  rw [one, Nat.one_mul] at bound
  omega

#print axioms one_raw_price_excluded
#print axioms successfulPriceDomain
#print axioms successfulFunding
#print axioms successfulFundingProductBound
#print axioms successfulMinimumMonotone

end Inv48.CurrentFunding
