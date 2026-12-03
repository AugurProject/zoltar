import Examples
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let roots := [
    `Inv64.SupplyHistory.balanceBudget,
    `Inv64.SupplyHistory.ordinaryRescue_success,
    `Inv64.SupplyHistory.Withdrawal.repBudget,
    `Inv64.SupplyHistory.Withdrawal.Opening.checkpoint,
    `Inv64.SupplyHistory.Withdrawal.single_eq,
    `Inv64.SupplyHistory.Withdrawal.rep_withdrawal_success,
    `Inv64.SupplyHistory.Examples.rescue_from_prefix,
    `Inv64.SupplyHistory.Examples.distinct_recipient,
    `Inv64.SupplyHistory.Examples.oracle_recipient]
  for root in roots do
    unless env.contains root do
      throwError "Missing audit root: {root}"
    let (_, collected) := ((CollectAxioms.collect root).run env).run {}
    let expected := [`propext, `Classical.choice, `Quot.sound]
    unless collected.axioms.size == expected.length &&
        collected.axioms.all expected.contains do
      throwError "Unexpected axioms for {root}: {collected.axioms}"
    logInfo m!"{root}: {collected.axioms}"
