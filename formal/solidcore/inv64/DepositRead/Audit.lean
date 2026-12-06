import Examples
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let roots := [
    `Inv64.DepositRead.resolve_direct,
    `Inv64.DepositRead.resolve_report,
    `Inv64.DepositRead.prefix_settles,
    `Inv64.DepositRead.live_read,
    `Inv64.DepositRead.checkpoint_preserves_positions,
    `Inv64.DepositRead.read_executes,
    `Inv64.DepositRead.entry_to_live_rescue,
    `Inv64.DepositRead.live_replacement,
    `Inv64.DepositRead.clock_cleared,
    `Inv64.DepositRead.clock_cleared_at_observed_price,
    `Inv64.DepositRead.projected_execution,
    `Inv64.DepositRead.canonical_execution,
    `Inv64.DepositRead.suffix_rollback,
    `Inv64.DepositRead.Examples.direct_owner,
    `Inv64.DepositRead.Examples.sponsored_owner,
    `Inv64.DepositRead.Examples.spoofed_report,
    `Inv64.DepositRead.push_preserves_epoch,
    `Inv64.DepositRead.Examples.parent_epoch,
    `Inv64.DepositRead.Examples.retired_already_claimed,
    `Inv64.DepositRead.Examples.retired_to_zero,
    `Inv64.DepositRead.Examples.fresh_rescue,
    `Inv64.DepositRead.Examples.child_fresh_rescue,
    `Inv64.suffix_rollback]
  for root in roots do
    unless env.contains root do
      throwError "Missing audit root: {root}"
    -- Lean 4.36 exports only `collectAxioms`.
    let collectedAxioms ← collectAxioms root
    let expected := [`propext, `Classical.choice, `Quot.sound]
    unless collectedAxioms.all expected.contains do
      throwError "Unexpected axioms for {root}: {collectedAxioms}"
    logInfo m!"{root}: {collectedAxioms}"
