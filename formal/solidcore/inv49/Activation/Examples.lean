import Activation

set_option autoImplicit false

namespace Inv49.Activation.Examples

open GenesisFunding
open FundingHistory
open CanonicalFunding (ReporterStorage approve)
open Inv64.CanonicalRescue (TokenState transferFrom maxWord)

private def key : Key := (0, 7)
private def foreign : Key := (1, 7)

private def book (escrow : Nat) : ReporterStorage :=
  { pointer := fun k => if k = key then 1 else if k = foreign then 2 else 3
    snapshot := fun id => if id = 1 then ⟨escrow, 42, 0, false⟩ else if id = 2 then ⟨5, 43, 3, false⟩ else ⟨0, 0, 0, false⟩
    lastId := 3
    history := fun u => if u = 1 then [(5, 0)] else []
    claims := fun _ _ => 9 }

private def invocation (escrow inventory : Nat) : Invocation :=
  { route := ⟨fun _ => ⟨key, some 5, 6, true, false⟩, fun _ => some 5, 5, 12⟩
    call := ⟨6, 8, 11⟩
    clocks := ⟨5, false, 5, false⟩
    reporters := book escrow
    genesis := ⟨0, [10].sum, 0⟩
    registryZero := 21
    genesisToken := 21
    zoltar := 13
    time := 5
    clockAt := id
    thresholdDivisor := 5
    burnDivisor := 5
    liveInventory := inventory }

private def initial (allowance : Nat) : TokenState :=
  ⟨fun a => if a = 11 then 50 else if a = 12 then 40 else if a = 14 then 20 else 0,
    fun a b => if a = 11 ∧ b = 12 then allowance else if a = 14 ∧ b = 13 then 10 else 0,
    110⟩

private def moved (s : TokenState) (op sender to amount : Nat) : TokenState :=
  (transferFrom s op sender to amount).getD s

private def trace (allowance shortfall remainder : Nat) : Trace :=
  let before := moved (initial allowance) 13 14 Source.burnAddress 10
  let funded := if shortfall = 0 then before else moved before 12 11 12 shortfall
  let approved := approve funded 12 13 20
  let admitted := moved approved 13 12 Source.burnAddress 20
  let sealApproved := if remainder = 0 then admitted else approve admitted 12 13 remainder
  let final := if remainder = 0 then admitted else moved sealApproved 13 12 Source.burnAddress remainder
  ⟨before, funded, approved, admitted, sealApproved, final, 110, 110, 110⟩

private theorem allocation (escrow : Nat) (k : Key) :
    (book escrow).pointer k ≤ (book escrow).lastId := by
  simp only [book]
  split
  · decide
  · split <;> decide

private theorem covered : Committed (deployed 110) (invocation 25 21) (trace 30 0 5) where
  authenticated := ⟨rfl, rfl, rfl, rfl, rfl⟩
  zero := rfl
  installed := rfl
  unforked := rfl
  timePositive := by decide
  liveClock := rfl
  sameTick := rfl
  sealNoAppend := rfl
  thresholdDivisor := by decide
  burnDivisor := by decide
  distinct := by decide
  payerNotBurn := by decide
  reporterNotBurn := by decide
  allocated := allocation 25
  escrowPositive := by decide
  live := Or.inl rfl
  reporterRead := rfl
  reporterBound := by decide
  fund := rfl
  fundedRead := rfl
  approval := ⟨by decide, by decide, rfl⟩
  nativeRead := rfl
  nativePositive := by decide
  admission := ⟨by decide, by decide, rfl⟩
  sealCovered := by decide
  sealStep := ⟨⟨by decide, by decide, rfl⟩, ⟨by decide, by decide, rfl⟩⟩
  sealSupply := by decide

private def deployment : Deployment :=
  ⟨fun _ => 5, fun _ => 22, fun _ => 12, fun _ => 13, fun _ _ => 21⟩

private def outside : String → Nat := fun owner => if owner = "CoordinatorClockReady" then 1 else 0

private def openingWorld : World := firstReturn (invocation 25 21) (trace 30 0 5) outside

private def settlementUpdate : World
  | .other "SecurityPoolSettlement" => (1 : Nat)
  | slot => openingWorld slot

private def before : World :=
  patch Source.demandSync
    (patch Source.settlementSeal
      (patch Source.capitalFreeze
        (patch Source.shell
          (patch Source.wrapperReturn (patch Source.admissionReturn openingWorld openingWorld) openingWorld)
          openingWorld)
        openingWorld)
      settlementUpdate)
    openingWorld

private def final : World :=
  patch Source.wrapperReturn (patch Source.shell before before) before

private theorem reaches :
    ReachesReporter (deployed 110) deployment (invocation 25 21) (trace 30 0 5) outside before := by
  refine ⟨covered, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, rfl, ?_⟩
  exact .next openingWorld (.next openingWorld (.next openingWorld
    (.next openingWorld (.next settlementUpdate (.next openingWorld (.done _))))))

private theorem returns : Returns (deployed 110) (invocation 25 21) before before final :=
  ⟨rfl, fun _ => rfl, .next before (.next before (.done _))⟩

theorem positiveFirstSealZeroReseal :
    remaining (invocation 25 21) (trace 30 0 5) = 5 ∧
    before.seal.migrationCredit = 21 ∧
    before (.other "SecurityPoolSettlement") = (1 : Nat) ∧
    resealRemaining before.seal = some 0 ∧
    final.seal = firstSeal (invocation 25 21) (trace 30 0 5) := by
  obtain ⟨zero, unchanged, _⟩ := successfulWrapper reaches returns
  exact ⟨rfl, rfl, rfl, zero, unchanged⟩

theorem sameQuestionAndClock :
    (final .clock) (final .genesis).forkTime = 5 ∧
    reporterRead final key = 21 ∧
    reporterRead final foreign = reporterRead before foreign := by
  obtain ⟨_, _, _, _, _, _, clock, own⟩ := linkedReads reaches
  obtain ⟨_, finalSeal, finalClock, reads⟩ := successfulWrapper reaches returns
  have time : (final .genesis).forkTime = (before .genesis).forkTime :=
    congrArg (fun (state : SealState) => state.genesis.forkTime)
      (finalSeal.trans (by rfl : firstSeal (invocation 25 21) (trace 30 0 5) = before.seal))
  exact ⟨by rw [finalClock, time]; exact clock, (reads key).trans own, reads foreign⟩

private def changedClock : World
  | .clock => fun t => t + 1
  | slot => before slot

theorem rejectsClockChange :
    ¬ Returns (deployed 110) (invocation 25 21) before changedClock changedClock := by
  intro returned
  have wrong := congrFun (returned.zeroClock rfl) 5
  exact (by decide : (6 : Nat) ≠ 5) wrong

end Inv49.Activation.Examples
