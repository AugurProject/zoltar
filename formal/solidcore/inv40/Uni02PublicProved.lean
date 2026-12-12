import Uni02PublicForkDenied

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
  for name in #[``Uni02.currentUniverseField,``Uni02.bindUniverse,``Uni02.aliasUniverse,
      ``Uni02.loadForkTime,``Uni02.forkTimeExpr,``Uni02.forkProgramRejected,
      ``Uni02.publicForkDenied] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected complete current fork-rejection axiom {dep}"

#print axioms Uni02.publicForkDenied
