import Inv43.NamedDeposit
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
  let env ← getEnv
  let modules := env.allImportedModuleNames
  let allowed : List Name := [`propext, `Classical.choice, `Quot.sound]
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
    -- Lean 4.36 exports only `collectAxioms`; take the union over the audited names.
    let mut reportAxioms : NameSet := {}
    for name in names do
      for ax in (← collectAxioms name) do
        reportAxioms := reportAxioms.insert ax
    for axiomName in reportAxioms.toList do
      unless allowed.contains axiomName || nativeDecideAxiom env axiomName do
        throwError "Unexpected axiom in {origin}: {axiomName}"
    logInfo m!"{origin}: {names.length} declarations, axioms {reportAxioms.toList}"

#print axioms Inv43NamedDeposit.checkedNamedDepositToLoad
