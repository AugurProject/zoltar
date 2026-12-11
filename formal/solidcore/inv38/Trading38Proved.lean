import Trading38ActualUpdates
import Trading38StorageHistory
import Trading38Fixtures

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
  for name in #[``Trading38.updateLinked,``Trading38.Update.updateExecution,``Trading38.Update.updateCall,
      ``Trading38.actualMint,``Trading38.actualBurn,``Trading38.actualTransfer,``Trading38.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP ledger axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.permanent,``Trading38.initializationToLock,``Trading38.transferToLock,
      ``Trading38.AuthorizationHistory.noPositiveLockSpend,``Trading38.permanentlyLocked,
      ``Trading38.initializedBooks,``Trading38.physicalInitialization,``Trading38.StorageRun.preserves,
      ``Trading38.physicalPermanent,``Trading38.mintReady,``Trading38.burnReady,``Trading38.transferReady] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP history axiom {dep}"

#print axioms Trading38.actualMint
#print axioms Trading38.actualTransfer
#print axioms Trading38.physicalPermanent
#print axioms Trading38.boundaries
