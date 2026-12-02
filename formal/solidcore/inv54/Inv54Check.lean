import Inv54Catalogue
import Lean.Util.CollectAxioms

open Lean Elab Command
open Inv51 Inv54

run_cmd do
  for root in [`Inv54.traversals, `Inv54.catalogue] do
    unless (← getEnv).contains root do
      throwError "Missing theorem {root}"
    let dependencies ← collectAxioms root
    for axiomName in dependencies do
      unless [`propext, `Classical.choice, `Quot.sound].contains axiomName do
        throwError "Unexpected axiom {axiomName} reachable from {root}"
    logInfo m!"{root}: {dependencies.toList}"

private def bid : Entry := (2, 4, 5)
private def book : Stored := encode (.node 2 4 5 (.node 1 4 2 .empty .empty) .empty)

-- An equal-price predecessor consumes two lots. Equality at the threshold
-- refunds the whole bid. One extra funded lot makes it partially filled.
example : bidPrefix bid book = some 2 := by decide
example : openRefund bid 2 3 6 8 = 15 ∧ closeFill book bid 2 6 8 0 = 0 := by decide
example : openRefund bid 2 3 6 12 = 0 ∧ closeFill book bid 2 6 12 0 = 1 := by decide

-- A higher floor can exclude a bid that floor zero would partially fill.
example : closeFill book bid 2 6 12 6 = 0 ∧ closeFill book bid 2 0 12 0 = 0 := by decide

-- A later equal-price bid stays behind the target. A cheaper bid can
-- rotate the tree and increase the target's rank without restoring fill.
example : bidPrefix bid (book.insert (3, 4, 1)) = some 2 := by decide
example :
    bidPrefix bid (book.insert (3, 2, 1)) = some 3 ∧
    closeFill (book.insert (3, 2, 1)) bid 3 6 8 0 = 0 := by decide
