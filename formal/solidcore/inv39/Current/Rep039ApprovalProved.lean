import Rep039ApprovalFixtures
import Rep039ApprovalHistory
import Rep039DelegateProved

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
  for name in #[``Rep039.Allowance.approveChecked,``Rep039.Allowance.directLink,
      ``Rep039.Allowance.actualApproval,``Rep039.Allowance.approvalReadback,
      ``Rep039.Allowance.approvalBooks,``Rep039.StorageWords.wfStore,
      ``Rep039.StorageWords.normRead,``Rep039.StorageWords.readBound,
      ``Rep039.Allowance.approvalWf,``Rep039.ApprovalSelector.selectorFound,
      ``Rep039.ApprovalSelector.selectorEqualsName,``Rep039.ApprovalSelector.fixtures,
      ``Rep039.ApprovalHistory.Call.linked,``Rep039.ApprovalHistory.Execution.linked] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP approval axiom {dep}"

#print axioms Rep039.Allowance.actualApproval
#print axioms Rep039.Allowance.approvalBooks
#print axioms Rep039.Allowance.approvalWf
#print axioms Rep039.ApprovalSelector.selectorEqualsName
#print axioms Rep039.ApprovalSelector.fixtures
#print axioms Rep039.ApprovalHistory.Execution.linked
