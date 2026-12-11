import Trading38TokenFixtures
import Trading38TokenLock
import Trading38AuthorizationLock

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
  for name in #[``Trading38.TokenHistory.preserves,``Trading38.TokenHistory.physicalLocked,
      ``Trading38.TokenHistory.noPositiveLockDebit,``Trading38.Auth.tokenBoundaries,``Trading38.Auth.AuthorizationCalls.preserves,
      ``Trading38.Auth.AuthorizationCalls.locked,``Trading38.Auth.AuthorizationCalls.noPositiveLockDebit,
      ``Trading38.Auth.actualPermitWf,``Trading38.Allowance.actualApprovalWf,
      ``Trading38.Transfer.actualTransferWf,``Trading38.Allowance.actualDelegateWf] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP token-history axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Auth.insertWf,``Trading38.Auth.storageToWordMapWf,``Trading38.Auth.adoptedWf,
      ``Trading38.Auth.echoWf,``Trading38.Auth.logPreservesTransient,``Trading38.Auth.afterFromWf,
      ``Trading38.Auth.afterToWf,``Trading38.Allowance.afterSpendWf] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP well-formedness axiom {dep}"

#print axioms Trading38.TokenHistory.preserves
#print axioms Trading38.TokenHistory.physicalLocked
#print axioms Trading38.TokenHistory.noPositiveLockDebit

#print axioms Trading38.Auth.tokenBoundaries
