import Inv49
import Inv49FundingSource

set_option autoImplicit false

namespace Inv49.FundingHistory

open Inv49

/-- Observations of the canonical route, indexed by the address the wrapper receives. -/
structure Ledger where
  key : Key
  registeredPool : Option Nat
  forker : Nat
  gameCanFork : Bool
  inheritedFixed : Bool

structure Route where
  ledgerAt : Nat → Ledger
  factoryPoolOf : Nat → Option Nat
  reporterAuthority : Nat
  reporter : Nat

def Authenticated (route : Route) (forker ledger : Nat) : Prop :=
  let q := route.ledgerAt ledger
  route.factoryPoolOf ledger = q.registeredPool ∧
  q.registeredPool = some route.reporterAuthority ∧
  q.forker = forker ∧ q.gameCanFork = true ∧ q.inheritedFixed = false

structure Opening where
  reporters : ReporterState
  theoreticalSupply : Nat → Nat
  thresholdDivisor : Nat
  burnDivisor : Nat
  repBalance : Nat → Nat → Nat -- universe, account

structure Call where
  forker : Nat
  ledger : Nat
  caller : Nat

/-- Callback locals obtained from the one authenticated ledger and its universe. -/
structure Funding where
  key : Key
  payer : Nat
  threshold : Nat

def funding (route : Route) (opening : Opening) (call : Call) : Funding :=
  let key := (route.ledgerAt call.ledger).key
  ⟨key, call.caller, thresholdAt (opening.theoreticalSupply key.1) opening.thresholdDivisor⟩

structure Clocks where
  liveTick : Nat
  liveAppend : Bool
  sealTick : Nat
  sealAppend : Bool

def liveState (opening : Opening) (f : Funding) (clocks : Clocks) : ReporterState :=
  freeze opening.reporters f.key.1 clocks.liveTick clocks.liveAppend

def pulls (live : ReporterState) (f : Funding) : List (Nat × Nat) :=
  Source.pulls f.payer (live.questions f.key).balance f.threshold

def debit (payer : Nat) (balance : Nat) (transfers : List (Nat × Nat)) : Nat :=
  transfers.foldl (fun remaining (sender, amount) =>
    if sender = payer then remaining - amount else remaining) balance

/-- Public observations after the native fork, the reporter seal and wrapper activation. -/
structure Result where
  reporters : ReporterState
  payerBalance : Nat
  transfers : List (Nat × Nat)
  nativeKey : Key
  nativeThreshold : Nat

/-- Premises on the projected successful execution, including the native threshold reread. -/
structure Checked (route : Route) (opening : Opening) (call : Call)
    (clocks : Clocks) (supplyBeforeBurn : Nat) : Prop where
  authenticated : Authenticated route call.forker call.ledger
  payerDistinct : call.caller ≠ route.reporter
  thresholdDivisorPositive : 0 < opening.thresholdDivisor
  burnDivisorPositive : 0 < opening.burnDivisor
  supplyStable : supplyBeforeBurn = opening.theoreticalSupply (funding route opening call).key.1
  thresholdPositive : 0 < (funding route opening call).threshold
  liveClaim :
    let f := funding route opening call
    let live := liveState opening f clocks
    (live.questions f.key).deadline = 0 ∨
      live.checkpoint f.key.1 (live.questions f.key).deadline = none
  escrowPositive :
    let f := funding route opening call
    0 < ((liveState opening f clocks).questions f.key).balance
  payerCovered :
    let f := funding route opening call
    f.threshold - ((liveState opening f clocks).questions f.key).balance ≤
      opening.repBalance f.key.1 f.payer

/-- Execute the projected effects in callback order. The wrapper suffix preserves
    these observations after the first seal. -/
def execute (route : Route) (opening : Opening) (call : Call)
    (clocks : Clocks) (supplyBeforeBurn : Nat) : Result :=
  let f := funding route opening call
  let live := liveState opening f clocks
  let transfers := pulls live f
  let written := writeTrigger live f.key f.threshold opening.burnDivisor
  { reporters := freeze written f.key.1 clocks.sealTick clocks.sealAppend
    payerBalance := debit f.payer (opening.repBalance f.key.1 f.payer) transfers
    transfers := transfers
    nativeKey := f.key
    nativeThreshold := thresholdAt supplyBeforeBurn opening.thresholdDivisor }

/-- A reverted wrapper has no committed step. -/
inductive Committed (route : Route) (opening : Opening) (call : Call)
    (clocks : Clocks) (supplyBeforeBurn : Nat) : Result → Prop where
  | commit (checked : Checked route opening call clocks supplyBeforeBurn) :
      Committed route opening call clocks supplyBeforeBurn
        (execute route opening call clocks supplyBeforeBurn)

/-- The literal INV-49 clause at the committed public boundary. The authenticated
    question and the observed threshold also identify the native fork receipt. -/
theorem literal {route : Route} {opening : Opening} {call : Call}
    {clocks : Clocks} {supplyBeforeBurn : Nat} {after : Result}
    (commit : Committed route opening call clocks supplyBeforeBurn after) :
    let key := (route.ledgerAt call.ledger).key
    let T := thresholdAt (opening.theoreticalSupply key.1) opening.thresholdDivisor
    let e := readBalance opening.reporters key
    let payerBefore := opening.repBalance key.1 call.caller
    Authenticated route call.forker call.ledger ∧
    0 < e ∧ after.nativeKey = key ∧ after.nativeThreshold = T ∧
    after.transfers = (if T - e = 0 then [] else [(call.caller, T - e)]) ∧
    after.payerBalance + (T - e) = payerBefore ∧
    after.reporters.claims = opening.reporters.claims ∧
    readBalance after.reporters key = max e T - T / opening.burnDivisor ∧
    (after.reporters.questions key).haircutPaid = true ∧
    (∀ other, other ≠ key →
      after.reporters.questions other = opening.reporters.questions other ∧
      readBalance after.reporters other = readBalance opening.reporters other) := by
  cases commit with
  | commit checked =>
    let f := funding route opening call
    let live := liveState opening f clocks
    let written := writeTrigger live f.key f.threshold opening.burnDivisor
    have admission := successfulAdmission opening.reporters f.key f.payer f.threshold
      opening.burnDivisor clocks.liveTick clocks.liveAppend false
      checked.liveClaim.symm checked.escrowPositive checked.burnDivisorPositive
    obtain ⟨transfer, claims, balance, haircut, frame, positive, _⟩ := admission
    have same : readBalance opening.reporters f.key = (live.questions f.key).balance := by
      rw [← freeze_balance opening.reporters f.key.1 clocks.liveTick clocks.liveAppend f.key]
      change readBalance live f.key = _
      have liveClaim : (live.questions f.key).deadline = 0 ∨
          live.checkpoint f.key.1 (live.questions f.key).deadline = none := checked.liveClaim
      rcases liveClaim with deadline | noCheckpoint
      · simp [readBalance, visible, deadline]
      · simp [readBalance, visible, noCheckpoint]
    have actualTransfers : pulls live f =
        (if f.threshold - readBalance opening.reporters f.key = 0 then []
         else [(f.payer, f.threshold - readBalance opening.reporters f.key)]) := by
      unfold pulls
      rw [← same]
      exact transfer
    have amountCovered : f.threshold - readBalance opening.reporters f.key ≤
        opening.repBalance f.key.1 f.payer := by
      rw [same]
      exact checked.payerCovered
    have payerDebit :
        debit f.payer (opening.repBalance f.key.1 f.payer) (pulls live f) +
          (f.threshold - readBalance opening.reporters f.key) =
        opening.repBalance f.key.1 f.payer := by
      rw [actualTransfers]
      split <;> simp_all [debit] <;> omega
    change Authenticated route call.forker call.ledger ∧
      0 < readBalance opening.reporters f.key ∧ f.key = f.key ∧
      thresholdAt supplyBeforeBurn opening.thresholdDivisor = f.threshold ∧ _
    rw [checked.supplyStable]
    refine ⟨checked.authenticated, positive, rfl, rfl, actualTransfers, payerDebit,
      claims, ?_, haircut, ?_⟩
    · change readBalance (freeze written f.key.1 clocks.sealTick clocks.sealAppend) f.key = _
      rw [freeze_balance]
      change readBalance (freeze written f.key.1 clocks.liveTick false) f.key = _ at balance
      rwa [freeze_balance] at balance
    · intro other distinct
      change other ≠ f.key at distinct
      change (freeze written f.key.1 clocks.sealTick clocks.sealAppend).questions other = _ ∧
        readBalance (freeze written f.key.1 clocks.sealTick clocks.sealAppend) other = _
      refine ⟨by simp [freeze, written, writeTrigger, live, liveState, distinct], ?_⟩
      have preserved := frame other distinct
      change readBalance (freeze written f.key.1 clocks.liveTick false) other = _ at preserved
      rw [freeze_balance] at preserved ⊢
      exact preserved

end Inv49.FundingHistory
