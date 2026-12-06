import Examples
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let expected := [`propext, `Classical.choice, `Quot.sound]
  for root in [`Inv64.RejectedDeposit.stale, `Inv64.RejectedDeposit.undersized,
      `Inv64.RejectedDeposit.Examples.direct_stale_at_expiry,
      `Inv64.RejectedDeposit.Examples.sponsored_one_unit_short] do
    unless env.contains root do
      throwError "Missing audit root: {root}"
    -- Lean 4.36 exports only `collectAxioms`.
    let collectedAxioms ← collectAxioms root
    unless collectedAxioms.size == expected.length && expected.all collectedAxioms.contains do
      throwError "{root}: expected {expected}, found {collectedAxioms}"
    logInfo m!"{root}: {collectedAxioms}"
