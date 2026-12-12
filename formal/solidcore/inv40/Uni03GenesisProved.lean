import Uni03GenesisFixtures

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
  for name in #[``Uni03.Genesis.source,``Uni03.Genesis.counterRegistered,``Uni03.Genesis.clockSeparation,
      ``Uni03.Genesis.afterTransferAll,``Uni03.Genesis.successful,``Uni03.Genesis.successIff,
      ``Uni03.Genesis.reverted,``Uni03.Genesis.successfulReadback,``Uni03.Genesis.historyPrefix,
      ``Uni03.Genesis.forkDeniedAfterHistory,``Uni03.Genesis.zeroValueForkDeniedAfterHistory,``Uni03.Genesis.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current genesis bookkeeping axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Uni03.Genesis.clockFits,``Uni03.Genesis.subUnderflow,``Uni03.Genesis.addOverflow,
      ``Uni03.Genesis.acceptedGuards,``Uni03.Genesis.outsideAfter,``Uni03.Genesis.countersAfter,``Uni03.Genesis.wordsAfter] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure genesis bookkeeping axiom {dep}"

#print axioms Uni03.Genesis.afterTransferAll
#print axioms Uni03.Genesis.historyPrefix
#print axioms Uni03.Genesis.forkDeniedAfterHistory
#print axioms Uni03.Genesis.fixtures
