import Inv43.NamedDeposit
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let env ← getEnv
  let modules := env.allImportedModuleNames
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound,
    `Lean.ofReduceBool, `Lean.trustCompiler]
  let entries := env.constants.toList.filterMap fun (name, _) => do
    let index ← env.getModuleIdxFor? name
    let origin ← modules[index.toNat]?
    if origin.toString.startsWith "Inv43." then some (origin, name) else none
  let expected := modules.filter (·.toString.startsWith "Inv43.")
  for origin in expected do
    let names := entries.filterMap fun (modName, name) =>
      if modName == origin then some name else none
    if names.isEmpty then
      throwError "No declarations found for {origin}"
    let (_, report) := ((names.forM CollectAxioms.collect).run env).run {}
    for axiomName in report.axioms do
      unless allowed.contains axiomName do
        throwError "Unexpected axiom in {origin}: {axiomName}"
    logInfo m!"{origin}: {names.length} declarations, axioms {report.axioms}"

#print axioms Inv43NamedDeposit.checkedNamedDepositToLoad
