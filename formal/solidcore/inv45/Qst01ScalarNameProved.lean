import Qst01GetterEarlyProved
import Qst01ScalarNameCall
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
  for name in #[``Inv45.NameSpec.labelNotMalformed,
      ``Inv45.NameSpec.malformedExactly,
      ``Inv45.NameSpec.scalarCall,
      ``Inv45.NameSpec.scalarCoherence,
      ``Inv45.NameSpec.scalarPublicCoherence] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current scalar-name coherence axiom {dep}"
