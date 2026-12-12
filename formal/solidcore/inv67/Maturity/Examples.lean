import Maturity.Reachability

namespace Inv67.Maturity

open Inv66

-- Existing holdings in a funded shared book. Two units of scaled
-- weight belong to other questions, whose cash stays in the active book.
private def opening : State :=
  ⟨⟨8, 0, 0, 5 * scale, 3 * scale, 3, 3⟩, 99, 99, 100, 0, false, 0, none⟩

private def scheduleClock : Clock := ⟨100, 100⟩
private def deadline : Nat := 100 + 7 * 86400
private def atDeadline : Clock := ⟨deadline, deadline⟩
private def afterDeadline : Clock := ⟨deadline + 1, deadline + 1⟩

private def scheduled : State :=
  { advance opening scheduleClock with reporting := true, deadline := deadline }

private def timely : State := checkpoint scheduled atDeadline
private def reserved : State := checkpoint timely afterDeadline
private def remaining : State := (burn reserved 2).2

private theorem schedule_step : Step opening .report 0 0 scheduled :=
  .report opening scheduleClock deadline
    (by unfold Clock.Valid; decide) (by decide) rfl rfl (by decide) (by decide)

private theorem opening_valid : opening.account.WellFormed :=
  ⟨by decide, by decide, by decide, by decide, by decide, by decide⟩

private theorem scheduled_suffix :
    Reach scheduled [.checkpoint, .completeSetBurn] 0 2 remaining := by
  have burnStep : Step timely .completeSetBurn 0 2 remaining :=
    .completeSetBurn timely afterDeadline 2 (by unfold Clock.Valid; decide)
      opening_valid (by decide) (by decide)
  exact .cons (.checkpoint scheduled atDeadline (by unfold Clock.Valid; decide))
    (.cons burnStep (.nil remaining))

theorem held_partial_burn_crosses_deadline :
    Reach opening [.report, .checkpoint, .completeSetBurn] 0 2 remaining ∧
    opening.Unscheduled ∧ opening.WellFormed ∧
    opening.account.weight ≤ opening.account.net ∧
    opening.account.held = 3 ∧
    timely.frozenCash = none ∧
    reserved.frozenCash = some 4 ∧
    reserved.account.weight = 2 * scale ∧ reserved.account.cash = 4 ∧
    reserved.account.carry = 800000000 ∧
    reserved.account.weight ≤ reserved.account.net ∧
    2 < timely.account.supply ∧
    remaining.account.held = 1 ∧ remaining.account.question = scale ∧
    remaining.frozenCash = some 2 ∧ remaining.quote = 2 ∧
    (afterBurn timely.account 2).1 = 3 :=
  ⟨.cons schedule_step scheduled_suffix, ⟨rfl, rfl, rfl⟩, opening_valid,
    by decide, by decide, by decide, by decide, by decide, by decide, by decide,
    by decide, by decide, by decide, by decide, by decide, by decide, by decide⟩

-- A trace can reach frozen backing without a reporting event inside the
-- trace if the opening state already contains the scheduled deadline.
example : Reach scheduled [.checkpoint, .completeSetBurn] 0 2 remaining ∧
    Event.report ∉ [.checkpoint, .completeSetBurn] ∧ ¬ remaining.Unscheduled :=
  ⟨scheduled_suffix, by simp, fun state => by cases state.1⟩

-- The modeled quote already uses the two floors after the deadline,
-- even when no call has persisted the reservation yet.
example : (advance timely afterDeadline).quote = 4 := by decide
example : (advance timely afterDeadline).frozenCash = none := rfl
example : opening.quote = 4 ∧ 2 + remaining.quote = opening.quote := by decide

-- Waiting past the question end alone does not install a deadline.
example : (checkpoint opening afterDeadline).frozenCash = none := rfl
example : ¬ mintOpen opening afterDeadline := fun h =>
  (by decide : ¬ afterDeadline.native < opening.questionEnd) h.2.1

private def empty : State :=
  { opening with account := ⟨0, 0, 0, 0, 0, 0, 0⟩, nativeTime := 98, bookTime := 98 }

private def purchaseClock : Clock := ⟨99, 99⟩
private def purchased : State :=
  { advance empty purchaseClock with account := afterMint empty.account 3 }

private def complete : State := (burn (checkpoint purchased afterDeadline) 3).2

-- A credited deposit and complete-set burn can straddle question end
-- without ever scheduling finality. The burn stays on the active book.
example : Reach empty [.purchase, .completeSetBurn] 3 3 complete ∧
    complete.Unscheduled ∧ 3 + complete.quote ≤ 3 := by
  have purchaseStep : Step empty .purchase 3 0 purchased :=
    .purchase empty purchaseClock 3 (by unfold Clock.Valid; decide)
      ⟨rfl, by decide, rfl, rfl⟩
      ⟨by decide, by decide, by decide, by decide, by decide, by decide⟩
      (by decide) (by decide)
  have burnStep : Step purchased .completeSetBurn 0 3 complete :=
    .completeSetBurn purchased afterDeadline 3 (by unfold Clock.Valid; decide)
      (by change purchased.account.WellFormed
          exact ⟨by decide, by decide, by decide, by decide, by decide, by decide⟩)
      (by decide) (by decide)
  have run : Reach empty [.purchase, .completeSetBurn] 3 3 complete :=
    .cons purchaseStep (.cons burnStep (.nil complete))
  have valid : complete.account.WellFormed :=
    ⟨by decide, by decide, by decide, by decide, by decide, by decide⟩
  have start : empty.Unscheduled := ⟨rfl, rfl, rfl⟩
  have noReport : Event.report ∉ [.purchase, .completeSetBurn] := by simp
  have finish := (run.activeRun noReport start valid).1
  have bound := deposits_funded_allowance (allowance := 0) run noReport start valid true
    (by intro impossible; cases impossible) (by decide)
  exact ⟨run, finish, bound⟩

#print axioms held_partial_burn_crosses_deadline

end Inv67.Maturity
