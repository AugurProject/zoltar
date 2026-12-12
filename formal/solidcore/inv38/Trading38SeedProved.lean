import Trading38SeedNoInit
import Trading38SeedNoDebit
import Trading38SeedFixtures
import Trading38SeedLock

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
  for name in #[``Trading38.actualSeedMints,``Trading38.SeedHistory.preserves,
      ``Trading38.SeedHistory.physicalLocked,``Trading38.SeedHistory.noReinitialization,
      ``Trading38.SeedHistory.noPositiveLockDebit,``Trading38.actualSeedBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected actual LP seed-history axiom {dep}"

#print axioms Trading38.actualSeedMints
#print axioms Trading38.SeedHistory.preserves
#print axioms Trading38.SeedHistory.physicalLocked
