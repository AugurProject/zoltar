import Trading38InitGuardHistory

private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Initializer.internalGetter,``Trading38.Initializer.sourcePrefix,
      ``Trading38.Initializer.initializedRejects,``Trading38.ContextHistory.rejectsInitializerGuard] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current initializer-guard axiom {dep}"

#print axioms Trading38.Initializer.initializedRejects
#print axioms Trading38.ContextHistory.rejectsInitializerGuard
