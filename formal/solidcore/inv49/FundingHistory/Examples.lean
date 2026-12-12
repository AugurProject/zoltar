import Inv49FundingHistory

set_option autoImplicit false

namespace Inv49.FundingHistory.Examples

open Inv49

private def target : Key := (3, 5)
private def neighbor : Key := (3, 6)
private def foreign : Key := (4, 5)

private def route : Route :=
  { ledgerAt := fun address =>
      if address = 7 then ⟨target, some 8, 9, true, false⟩
      else ⟨neighbor, none, 9, true, false⟩
    factoryPoolOf := fun _ => some 8
    reporterAuthority := 8
    reporter := 12 }

private def call : Call := ⟨9, 7, 11⟩
private def clocks : Clocks := ⟨4, true, 6, true⟩

private def opening (escrow : Nat) : Opening :=
  { reporters :=
      { questions := fun key =>
          if key = target then ⟨escrow, 33, 7, false⟩ else ⟨17, 44, 5, false⟩
        checkpoint := fun u _ => if u = 4 then some 3 else none
        claims := fun _ _ => 42 }
    theoreticalSupply := fun u => if u = 3 then 39 else 101
    thresholdDivisor := 4
    burnDivisor := 3
    repBalance := fun _ _ => 20 }

private theorem committed (escrow : Nat) (positive : 0 < escrow) :
    Committed route (opening escrow) call clocks 39
      (execute route (opening escrow) call clocks 39) := by
  apply Committed.commit
  refine ⟨?_, by decide, by change 0 < 4; decide, by change 0 < 3; decide, rfl,
    by simp [funding, thresholdAt, opening, route, call, target], Or.inr rfl, positive, ?_⟩
  · exact ⟨rfl, rfl, rfl, rfl, rfl⟩
  · simp [funding, thresholdAt, opening, route, call, target, liveState, freeze]
    omega

example :
    let after := execute route (opening 7) call clocks 39
    after.nativeKey = target ∧ after.nativeThreshold = 10 ∧
    after.transfers = [(11, 3)] ∧ after.payerBalance = 17 ∧
    readBalance after.reporters target = 7 ∧ after.reporters.claims target 11 = 42 ∧
    after.reporters.checkpoint 3 5 = some 3 ∧ readBalance after.reporters neighbor = 17 ∧
    readBalance after.reporters foreign = 0 := by
  decide

example :
    let after := execute route (opening 14) call clocks 39
    after.transfers = [] ∧ after.payerBalance = 20 ∧
    readBalance after.reporters target = 11 := by
  decide

example : (execute route (opening 10) call clocks 39).transfers = [] := by decide

example : (execute route (opening 7) call clocks 39).nativeThreshold =
    (funding route (opening 7) call).threshold :=
  (literal (committed 7 (by decide))).2.2.2.1

example (after : Result) :
    ¬ Committed route (opening 7) { call with ledger := 10 } clocks 39 after := by
  intro history
  cases history with
  | commit checked =>
    have registered := checked.authenticated.2.1
    change (none : Option Nat) = some 8 at registered
    cases registered

example (after : Result) : ¬ Committed route (opening 7) call clocks 40 after := by
  intro history
  cases history with
  | commit checked =>
    have stable := checked.supplyStable
    change 40 = 39 at stable
    contradiction

end Inv49.FundingHistory.Examples
