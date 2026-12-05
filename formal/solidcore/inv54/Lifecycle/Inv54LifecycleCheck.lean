import Inv54Lifecycle
import Lean.Util.CollectAxioms

open Lean Elab Command
open Inv51 Inv54 Inv54.Lifecycle

run_cmd do
  for root in [`Inv54.Lifecycle.quote_eligibility, `Inv54.Lifecycle.refund_then_position] do
    let dependencies ← collectAxioms root
    for axiomName in dependencies do
      unless [`propext, `Classical.choice, `Quot.sound].contains axiomName do
        throwError "Unexpected axiom {axiomName} reachable from {root}"
    logInfo m!"{root}: {dependencies.toList}"

private def terms : Terms := ⟨10, 3, 6, 8, 2, 1⟩
private def target : Target := ⟨(2, 4, 5), 9⟩
private def auction : Auction :=
  ⟨2, encode (.node 2 4 5 (.node 1 4 2 .empty .empty) .empty)⟩
private def beforeRefund : OpenState := ⟨auction, false⟩
private def afterRefund : OpenState := ⟨auction, true⟩

example : earlyQuote terms target true false 2 = 0 := by decide
example : earlyQuote terms target false true 2 = 0 := by decide
example : earlyQuote terms { target with owner := 0 } false false 2 = 0 := by decide
example : refund terms target beforeRefund 9 10 2 = some (15, afterRefund) := by rfl
example : refund terms target beforeRefund 8 10 2 = none := by rfl
example : refund terms target afterRefund 9 10 2 = none := by rfl

example : finalize terms afterRefund 1 9 true 4 2 = none := by rfl
example : finalize terms afterRefund 1 10 true 3 2 = none := by rfl
example :
    (finalize terms afterRefund 1 10 true 4 2).bind (fun s => bidPosition target s 2) =
      some (9, 0) := by rfl
example :
    (finalize terms afterRefund 1 10 false 3 6).map ClosedState.recordedLots = some 0 := by rfl

-- Read the recorded clearing across both clamps, even for a settled bid.
example :
    (finalize terms afterRefund 1 10 true 4 3).bind (fun s => bidPosition target s 2) =
      some (9, 1) := by rfl
