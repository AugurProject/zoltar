import Examples
import Lean.Util.CollectAxioms

/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd do
  let common : List Name := [``propext, ``Classical.choice, ``Quot.sound]
  for (root, expected, native) in [
      (``Inv39.FactoryExecution.sourceFactoryProjection, common, false),
      (``Inv39.FactoryExecution.freshResult, common, true),
      (``Inv39.FactoryExecution.freshInstall, common, true),
      (``Inv39.FactoryExecution.splitFresh, common, true),
      (``Inv39.FactoryExecution.splitReuse, common, true),
      (``Inv39.FactoryExecution.standaloneInstall, common, true),
      (``Inv39.FactoryExecution.splitInstallsThenReuses, common, true),
      (``Inv39.FactoryExecution.storedRowAndIndex, common, true)] do
    let actual ← collectAxioms root
    let env ← getEnv
    let natives := actual.filter (nativeDecideAxiom env)
    unless actual.all (fun a => expected.contains a || natives.contains a) &&
        expected.all actual.contains && natives.isEmpty == !native do
      throwError "Axiom drift in {root}: {actual}, expected {expected} and native evaluation {native}"
    logInfo m!"{root}: {actual}"
