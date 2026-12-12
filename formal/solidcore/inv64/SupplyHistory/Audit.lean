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
    -- Lean 4.36 exports only `collectAxioms`.
    let collectedAxioms ← collectAxioms root
    let expected := [`propext, `Classical.choice, `Quot.sound]
    unless collectedAxioms.size == expected.length &&
        collectedAxioms.all expected.contains do
      throwError "Unexpected axioms for {root}: {collectedAxioms}"
    logInfo m!"{root}: {collectedAxioms}"
