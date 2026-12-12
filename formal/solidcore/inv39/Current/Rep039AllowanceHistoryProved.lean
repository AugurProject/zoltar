import Rep039AllowanceHistoryFixtures
import Rep039ApprovalProved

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
  for name in #[``Rep039.Transfer.transferCallFramed,``Rep039.Allowance.delegateBodyFramed,
      ``Rep039.Allowance.publicTransferFromFramed,``Rep039.Allowance.afterSpendWf,
      ``Rep039.Allowance.actualDelegateWf,``Rep039.AllowanceHistory.Call.linked,
      ``Rep039.AllowanceHistory.Execution.linked,``Rep039.AllowanceHistory.Trace.ledger,
      ``Rep039.AllowanceHistory.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP allowance-history axiom {dep}"

#print axioms Rep039.Allowance.publicTransferFromFramed
#print axioms Rep039.Allowance.actualDelegateWf
#print axioms Rep039.AllowanceHistory.Execution.linked
#print axioms Rep039.AllowanceHistory.Trace.ledger
#print axioms Rep039.AllowanceHistory.fixtures
