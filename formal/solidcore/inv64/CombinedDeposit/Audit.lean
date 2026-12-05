import Examples
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  for root in [
      `Inv64.CombinedDeposit.route_owner,
      `Inv64.CombinedDeposit.completed_target_guard,
      `Inv64.CombinedDeposit.succeeds,
      `Inv64.CombinedDeposit.child_budget,
      `Inv64.CombinedDeposit.Examples.keyed_prices,
      `Inv64.CombinedDeposit.Examples.original_budget_rejected,
      `Inv64.CombinedDeposit.Examples.expired_canonical_price,
      `Inv64.CombinedDeposit.Examples.direct_raises_target,
      `Inv64.CombinedDeposit.Examples.sponsored_raises_target] do
    unless env.contains root do
      throwError "Missing audit root: {root}"
    let (_, collected) := ((CollectAxioms.collect root).run env).run {}
    unless collected.axioms.all ([`propext, `Classical.choice, `Quot.sound].contains) do
      throwError "Unexpected axioms for {root}: {collected.axioms}"
    logInfo m!"{root}: {collected.axioms}"
