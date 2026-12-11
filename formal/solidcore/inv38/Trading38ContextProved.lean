import Trading38ContextFixtures
import Trading38ContextLock
import Trading38ContextEmbedding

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
  for name in #[``Trading38.ContextHistory.preserves,``Trading38.ContextHistory.physicalLocked,
      ``Trading38.ContextHistory.noPositiveLockDebit,``Trading38.TokenHistory.contextual,``Trading38.Auth.contextBoundaries,
      ``Trading38.Transfer.actualPublicTransferAt,``Trading38.Transfer.actualTransferWfAt,
      ``Trading38.Allowance.actualApprovalWfAt,``Trading38.Allowance.actualDelegateWfAt] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP token-history axiom {dep}"

#print axioms Trading38.ContextHistory.preserves
#print axioms Trading38.ContextHistory.physicalLocked
#print axioms Trading38.ContextHistory.noPositiveLockDebit
#print axioms Trading38.TokenHistory.contextual
