import Inv48RoundedMinimumReturnPublic
open SolidCore.Solidity SolidCore.Solidity.Source EvmCompiler.Simulation
namespace Inv48.RawPriceMonotone
open Inv48.MinimumSuccessWords
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- Exactly one retained public execution, with its own dependent helper cuts. -/
structure Run where
  /-- Fuel of the public call. -/
  n : Nat
  /-- Execution context of the public call. -/
  context : Context
  /-- Contract state at the public call. -/
  state : State
  /-- Proposed price argument. -/
  price : Nat
  /-- Interaction transcript of the call. -/
  trace : Interaction.Transcript
  /-- ABI result of the call. -/
  out : ABI.AbiCallResult
  /-- Recovered minimum-getter execution with its collateral and REP operand reads. -/
  observation : Inv48.MinimumRepOperand.Observation n context state price trace out
  /-- Clone deployment facts at the collateral exposure read. -/
  collateral : Inv48.CollateralCloneStage.Deployment observation.source.collateral.joined.context observation.source.collateral.joined.caller
  /-- Deployment facts for the collateral base operand. -/
  base : Inv48.CollateralReturnedMinimum.BaseDeployment observation.source.collateral.joined
  /-- Clone deployment facts at the REP exposure read. -/
  rep : Inv48.RepReturnedMinimum.Deployment observation.rep.joined.context observation.rep.joined.caller
  /-- The collateral exposure oracle response is canonical. -/
  collateralOracle : CanonicalOracle observation.source.collateral.joined.context observation.source.collateral.joined.start collateral.root
    (Inv48.CollateralCloneStage.bytes collateral) observation.source.collateral.joined.during
  /-- The REP exposure oracle response is canonical. -/
  repOracle : CanonicalOracle observation.rep.joined.context observation.rep.joined.start rep.root
    (Inv48.RepReturnedMinimum.bytes rep) observation.rep.joined.during

/-- `response` answers the collateral exposure `staticcall` of run `r`. -/
def collateralEvent (r : Run) (response : CallResponse) := OracleEvent
  r.observation.source.collateral.joined.context r.observation.source.collateral.joined.start
  r.collateral.root (Inv48.CollateralCloneStage.bytes r.collateral) r.observation.source.collateral.joined.during response
/-- `response` answers the REP exposure `staticcall` of run `r`. -/
def repEvent (r : Run) (response : CallResponse) := OracleEvent
  r.observation.rep.joined.context r.observation.rep.joined.start
  r.rep.root (Inv48.RepReturnedMinimum.bytes r.rep) r.observation.rep.joined.during response

/-- World observed by the collateral exposure `staticcall` of run `r`. -/
def collateralWorld (r : Run) := snapshotWorld r.observation.source.collateral.joined.context r.observation.source.collateral.joined.start.state
/-- World observed by the REP exposure `staticcall` of run `r`. -/
def repWorld (r : Run) := snapshotWorld r.observation.rep.joined.context r.observation.rep.joined.start.state

/-- Valuations use the real query world, feed, security pool and universe. -/
structure StableExposure (low high : Run) where
  /-- Collateral exposure as a function of query world, caller, security pool and universe. -/
  collateralAt : SolidCore.Solidity.Shared.OpenWorld → Nat → Nat → Nat → Nat
  /-- REP exposure as a function of query world, caller, security pool and universe. -/
  repAt : SolidCore.Solidity.Shared.OpenWorld → Nat → Nat → Nat → Nat
  /-- Both runs' collateral responses decode to `collateralAt` of their query. -/
  collateralFidelity : ∀ r ∈ [low, high], ∀ response, collateralEvent r response →
    Inv48.ExposureComparison.decoded response (collateralAt (collateralWorld r)
      r.observation.source.collateral.joined.context.self r.collateral.root (Inv48.CloneRead.decode r.collateral.universeBytes))
  /-- Both runs' REP responses decode to `repAt` of their query. -/
  repFidelity : ∀ r ∈ [low, high], ∀ response, repEvent r response →
    Inv48.ExposureComparison.decoded response (repAt (repWorld r)
      r.observation.rep.joined.context.self r.rep.root (Inv48.CloneRead.decode r.rep.universeBytes))
  /-- The collateral exposure is the same for both runs. -/
  collateralFrozen : collateralAt (collateralWorld low) low.observation.source.collateral.joined.context.self low.collateral.root (Inv48.CloneRead.decode low.collateral.universeBytes) =
    collateralAt (collateralWorld high) high.observation.source.collateral.joined.context.self high.collateral.root (Inv48.CloneRead.decode high.collateral.universeBytes)
  /-- The REP exposure is the same for both runs. -/
  repFrozen : repAt (repWorld low) low.observation.rep.joined.context.self low.rep.root (Inv48.CloneRead.decode low.rep.universeBytes) =
    repAt (repWorld high) high.observation.rep.joined.context.self high.rep.root (Inv48.CloneRead.decode high.rep.universeBytes)

/-- Values recovered from run `r`: the two exposure reads, the collateral and REP minima, and the encoded maximum. -/
structure Certificate (r : Run) where
  /-- Response to the collateral exposure read. -/
  collateralResponse : CallResponse
  /-- Response to the REP exposure read. -/
  repResponse : CallResponse
  /-- Decoded collateral exposure. -/
  x : Nat
  /-- Decoded REP exposure. -/
  y : Nat
  /-- Collateral minimum. -/
  C : Nat
  /-- REP minimum. -/
  R : Nat
  /-- `collateralResponse` answers the run's collateral exposure read. -/
  collateralRead : collateralEvent r collateralResponse
  /-- The collateral exposure read succeeds. -/
  collateralSuccess : collateralResponse.success = true
  /-- The collateral exposure is a word. -/
  collateralFit : x < Inv32Division.R
  /-- `collateralResponse` decodes to `x`. -/
  collateralDecoded : Inv48.ExposureComparison.decoded collateralResponse x
  /-- The collateral minimum is the base operand plus `ceilDiv(x, 100)`. -/
  collateralFormula : C = r.base.base + Inv03.ceilQuot x 100
  /-- The collateral minimum is a word. -/
  Cfit : C < Inv32Division.R
  /-- `repResponse` answers the run's REP exposure read. -/
  repRead : repEvent r repResponse
  /-- The REP exposure read succeeds. -/
  repSuccess : repResponse.success = true
  /-- The REP exposure is a word. -/
  repFit : y < Inv32Division.R
  /-- `repResponse` decodes to `y`. -/
  repDecoded : Inv48.ExposureComparison.decoded repResponse y
  /-- The REP minimum is `ceilDiv(y, 100)`. -/
  repFormula : R = Inv03.ceilQuot y 100
  /-- The REP minimum is a word. -/
  Rfit : R < Inv32Division.R
  /-- The price-scaled REP minimum is a word. -/
  quotientFit : Inv03.ceilQuot (R*10^18) r.price < Inv32Division.R
  /-- The call returns the larger of the collateral minimum and the price-scaled REP minimum. -/
  bytes : r.out.output = ABI.encodeWord (max C (Inv03.ceilQuot (R*10^18) r.price))
  /-- The returned value is the least amount covering both minima. -/
  least : ∀ amount, max C (Inv03.ceilQuot (R*10^18) r.price) ≤ amount ↔ C ≤ amount ∧ R*10^18 ≤ amount*r.price

/-- Returned minimum: the larger of the collateral minimum and the price-scaled REP minimum. -/
def value (s : Certificate r) := max s.C (Inv03.ceilQuot (s.R*10^18) r.price)

theorem recover (r : Run) : Nonempty (Certificate r) := by
  obtain ⟨cr,x,C,rr,y,R,ce,cs,xf,xd,cf,Cf,re,rs,yf,yd,rf,Rf,qf,bytes,least⟩ :=
    Inv48.RoundedMinimumReturn.transport r.observation r.collateral r.base r.collateralOracle r.rep r.repOracle
  exact ⟨⟨cr,rr,x,y,C,R,ce,cs,xf,xd,cf,Cf,re,rs,yf,yd,rf,Rf,qf,bytes,least⟩⟩

/-- No equality of C/R or comparison of results is supplied. -/
theorem comparison (low high : Run) (sameBase : low.base.base = high.base.base)
    (stable : StableExposure low high) (rise : low.price ≤ high.price) :
    ∃ l : Certificate low, ∃ h : Certificate high, value h ≤ value l := by
  obtain ⟨l⟩ := recover low
  obtain ⟨h⟩ := recover high
  have lx := Inv48.ExposureComparison.decoded_unique l.collateralDecoded
    (stable.collateralFidelity low (by simp) _ l.collateralRead)
  have hx := Inv48.ExposureComparison.decoded_unique h.collateralDecoded
    (stable.collateralFidelity high (by simp) _ h.collateralRead)
  have ly := Inv48.ExposureComparison.decoded_unique l.repDecoded
    (stable.repFidelity low (by simp) _ l.repRead)
  have hy := Inv48.ExposureComparison.decoded_unique h.repDecoded
    (stable.repFidelity high (by simp) _ h.repRead)
  have ex : l.x = h.x := lx.trans (stable.collateralFrozen.trans hx.symm)
  have ey : l.y = h.y := ly.trans (stable.repFrozen.trans hy.symm)
  refine ⟨l,h,?_⟩
  unfold value
  rw [h.collateralFormula,h.repFormula,l.collateralFormula,l.repFormula,← sameBase,← ex,← ey]
  exact Inv48.monotonePrice _ _ _ _ low.observation.source.suffix.original.positive rise
end Inv48.RawPriceMonotone
