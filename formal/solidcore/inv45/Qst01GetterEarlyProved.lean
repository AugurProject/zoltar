import Qst01GetterEarlyFixtures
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
  for name in #[``Inv45.GetterEarly.prepare,
      ``Inv45.GetterEarly.classifyEarly,
      ``Inv45.GetterEarly.execution,
      ``Inv45.GetterEarly.selectorEarly,
      ``Inv45.GetterEarly.invalidSelector,
      ``Inv45.GetterEarly.malformedSelector,
      ``Inv45.GetterEarly.zeroTickName,
      ``Qst01.earlyNameBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current early-name refinement axiom {dep}"
