import Composition

namespace ChildHistory

open Inv29.RecoveryTrace (payload)
open Inv28.ObservationWrites (project slots)

def exampleChild : Child := ⟨100, 2, 1, 200, 480, 1, 1⟩

def exampleCall : ReportCall exampleChild where
  candidate := ⟨1, 1000, 1001, 1002, 10⟩
  game := ⟨100, 3, exampleChild.close - 490, exampleChild.close - 9, 1⟩
  outcome := .pending
  batchRuns := 0
  entry := .recovery 1
  kept := true
  now := exampleChild.close - 8
  fork := 0
  started := true
  fee := 10
  processing := false
  economic := true
  repBudget := true
  liquidationPositive := true
  hasBatch := true
  settlementGuard := by decide

def equalTimeCall : ReportCall exampleChild :=
  { exampleCall with
    candidate := {exampleCall.candidate with id := 2}
    game := {exampleCall.game with amount2 := 7}
    entry := .latest 2 }

def callback : ReportCall exampleChild :=
  { exampleCall with
    entry := .callback (payload exampleCall.candidate exampleCall.game)
    now := exampleCall.game.settledAt }

-- The same escrow has no committed write at the excessive fee or on rollback.
example : (reportStep {callback with fee := 11} blankWords).2 = [] ∧
    (reportStep {callback with kept := false} blankWords).2 = [] := by decide

-- A later recovery uses the recorded observation and writes the two funded limits.
example : project slots (reports exampleChild blankWords
    [{callback with fee := 11}, exampleCall]).1 =
    ⟨3 * Inv20.pricePrecision / 100, 1, exampleChild.close - 10, 9900, 300⟩ := rfl

-- Both successful routes are admitted, but the latest recovery cannot replace equal-time words.
example : let h := reports exampleChild blankWords [callback, equalTimeCall]
    h.2.length = 2 ∧
      project slots h.1 = ⟨3 * Inv20.pricePrecision / 100, 1, exampleChild.close - 10, 9900, 300⟩ :=
  ⟨rfl, rfl⟩

-- The exact close blocks an otherwise fresh, strictly newer settled report.
def atCutoff : ReportCall exampleChild :=
  { equalTimeCall with
    game := ⟨100, 7, exampleChild.close - 481, exampleChild.close, 1⟩
    now := exampleChild.close
    settlementGuard := by decide }

example : let h := reports exampleChild blankWords [callback, atCutoff]
    h.2.length = 1 ∧
      project slots h.1 = ⟨3 * Inv20.pricePrecision / 100, 1, exampleChild.close - 10, 9900, 300⟩ :=
  ⟨rfl, rfl⟩

private def imported : Capital := ⟨7, ⟨.leaf 7, .empty, .empty⟩, 0⟩

private def delayed : History exampleChild where
  native := .forked (Inv20.earliest 1) (by decide)
  readTime := Inv20.earliest 1 + 1
  atClose := imported
  atRead := imported
  capitalBefore := .next .nil (.choose 2 7 .active (.leaf 7) (by decide) (by decide) .empty)
  capitalAfter := .next .nil .checkpoint
  pre := [exampleCall]
  post := [atCutoff]
  late := by simp [atCutoff, equalTimeCall, exampleCall]

private def auction : ClosingRead.Auction := ⟨2, 100, 300, 10000, 3, 100000⟩

example :
    let q := closeQuote exampleChild (reports exampleChild blankWords delayed.pre).1
    let later := closeQuote exampleChild (reports exampleChild blankWords (delayed.pre ++ delayed.post)).1
    let fork := forkAt delayed.native delayed.readTime
    ClosingRead.exposure auction delayed.atRead.read = 207 ∧
    fork = Inv20.earliest 1 ∧
    ClosingRead.operands 1 (forkAt delayed.native exampleChild.close) auction delayed.atClose.read q = (2, 6) ∧
    ClosingRead.operands 1 fork auction delayed.atRead.read later = (2, 6) := by
  obtain ⟨_, _, sameOperands, eligible⟩ := child_close exampleChild delayed auction (by decide)
  have funded := eligible.mpr ⟨by decide, by decide, by decide, by decide⟩
  have atRead := ClosingRead.eligible_operands _ _ _ _ _ funded
  have rounded : ClosingRead.floorFor auction
      (closeQuote exampleChild (reports exampleChild blankWords (delayed.pre ++ delayed.post)).1).price = 6 := by decide
  rw [rounded] at atRead
  exact ⟨child_exposure exampleChild delayed auction (by decide), by decide, sameOperands.symm.trans atRead, atRead⟩

end ChildHistory
