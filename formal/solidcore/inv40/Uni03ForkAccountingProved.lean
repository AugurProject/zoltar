import Uni03ForkAccountingReadback
import Uni03ForkAccountingFixtures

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
  for name in #[``Uni03.source,``Uni03.snapshotRegistered,``Uni03.migrationRegistered,``Uni03.eventRegistered,
      ``Uni03.accountingSuffix,``Uni03.physicalAccounting,``Uni03.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current UNI-03/08 accounting axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Uni03.LocalWords.wordEdit,``Uni03.thresholdBound,``Uni03.thresholdZeroIff,``Uni03.haircutBound,``Uni03.conserved,
      ``Uni03.orderedReadback,``Uni03.orderedFrame,``Uni03.retainedFourFifths,``Uni03.snapshotExact,``Uni03.creditFits,``Uni03.snapshotFits] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure UNI-03/08 accounting axiom {dep}"

#print axioms Uni03.accountingSuffix
#print axioms Uni03.fixtures
