import Rep039BurnFixtures

namespace Rep039.Burn
theorem standaloneInput : SolidCore.Solidity.Inv39Generated.importedSourceName="contracts/ReputationToken.sol" := rfl
end Rep039.Burn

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
  for name in #[``Rep039.Burn.linked,``Rep039.Burn.goRun,``Rep039.Burn.eventRegistered,
      ``Rep039.Burn.emitRun,``Rep039.Burn.burnEffects,``Rep039.Burn.wrapAuthorized,
      ``Rep039.Burn.publicBurn,``Rep039.Burn.publicBurnBoth,``Rep039.Burn.selectorFound,
      ``Rep039.Burn.publicSelector,``Rep039.Burn.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP burn axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Rep039.Burn.resolve,``Rep039.Burn.eventEncoded,``Rep039.Burn.standaloneInput] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure current REP burn axiom {dep}"

#print axioms Rep039.Burn.publicSelector
#print axioms Rep039.Burn.fixtures
