import Uni03GenesisProved
import Uni03ForkAccountingProved
import Uni02ForkValueFixtures
import Uni02PublicProved
import Uni02Counterexample
import Uni02GuardExecution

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
  for name in #[``Uni02.sourcePrefix,``Uni02.metadata,``Uni02.unknownUniverse,``Uni02.alreadyForked] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current UNI-02 guard axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Uni02.forkGuardRejects,``Uni02.tokenGuardRejects] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure UNI-02 guard axiom {dep}"

#print axioms Uni02.forkGuardRejects
#print axioms Uni02.tokenGuardRejects
#print axioms Uni02.unknownUniverse
#print axioms Uni02.alreadyForked
