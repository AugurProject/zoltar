import Examples
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let common : List Name := [``propext, ``Classical.choice, ``Quot.sound]
  let native : List Name := [``Lean.ofReduceBool, ``Lean.trustCompiler]
  for (root, expected) in [
      (``Inv39.FactoryExecution.sourceFactoryProjection, common),
      (``Inv39.FactoryExecution.freshResult, common ++ native),
      (``Inv39.FactoryExecution.freshInstall, common ++ native),
      (``Inv39.FactoryExecution.splitFresh, common ++ native),
      (``Inv39.FactoryExecution.splitReuse, common ++ native),
      (``Inv39.FactoryExecution.standaloneInstall, common ++ native),
      (``Inv39.FactoryExecution.splitInstallsThenReuses, common ++ native),
      (``Inv39.FactoryExecution.storedRowAndIndex, common ++ native)] do
    let actual ← collectAxioms root
    unless actual.all expected.contains && expected.all actual.contains do
      throwError "Axiom drift in {root}: {actual}, expected {expected}"
    logInfo m!"{root}: {actual}"
