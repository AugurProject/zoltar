import Inv08MainInitializeEffects
import Inv08MainInitializeCall
import Inv08MainInitializeFixtures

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
  for name in #[``Inv08.MainInitialize.execute,``Inv08.MainInitialize.call,
      ``Inv08.MainInitialize.selectorCallWithContext,``Inv08.MainInitialize.durationWriteRuns,
      ``Inv08.MainInitialize.initializedFields,``Inv08.MainInitialize.initializedNotFresh,
      ``Inv08.MainInitialize.boundaries,``Inv08.MainInitialize.noncanonicalNamePanic] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 initializer axiom {dep}"

#print axioms Inv08.MainInitialize.selectorCallWithContext
#print axioms Inv08.MainInitialize.initializedFields
#print axioms Inv08.MainInitialize.boundaries
#print axioms Inv08.MainInitialize.noncanonicalNamePanic
