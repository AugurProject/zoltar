import Trading38PublicLock
import Trading38PermitFixtures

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
  for name in #[``Trading38.Allowance.PublicHistory.preserves,``Trading38.Allowance.PublicHistory.physicalLocked,
      ``Trading38.Transfer.publicTransferBooks,``Trading38.Auth.sigGuard,``Trading38.Auth.actualPermit,
      ``Trading38.Auth.actualPermitBooks,``Trading38.Auth.permitBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP public/permit axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Auth.permitBooks,``Trading38.Auth.wfStore,``Trading38.Auth.normRead,
      ``Trading38.Auth.echoSlots] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP permit-readback axiom {dep}"

#print axioms Trading38.Allowance.PublicHistory.physicalLocked
#print axioms Trading38.Auth.actualPermit
#print axioms Trading38.Auth.actualPermitBooks
#print axioms Trading38.Auth.permitBoundaries
