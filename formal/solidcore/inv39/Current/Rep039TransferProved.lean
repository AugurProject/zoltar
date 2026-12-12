import Rep039TransferFixtures
import Rep039TransferHistoryFixtures
import Rep039HistoryProved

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
  for name in #[``Rep039.Transfer.publicLink,``Rep039.Transfer.transferCall,
      ``Rep039.Transfer.goRun,``Rep039.Transfer.body,``Rep039.Transfer.publicTransfer,
      ``Rep039.Transfer.goRejected,``Rep039.Transfer.bodyRejected,``Rep039.Transfer.transferRejected,
      ``Rep039.Transfer.successfulTransfer,``Rep039.Transfer.selectorFound,``Rep039.Transfer.selectorEqualsName,
      ``Rep039.Transfer.fixtures,``Rep039.TransferHistory.Call.linked,``Rep039.TransferHistory.Execution.ofPrior,
      ``Rep039.TransferHistory.Execution.linked,``Rep039.TransferHistory.mintBudget,
      ``Rep039.TransferHistory.record,``Rep039.TransferHistory.trace,
      ``Rep039.TransferHistory.Trace.ledger,``Rep039.TransferHistory.Trace.budget,
      ``Rep039.TransferHistory.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP transfer/history axiom {dep}"

#print axioms Rep039.Transfer.successfulTransfer
#print axioms Rep039.Transfer.selectorEqualsName
#print axioms Rep039.TransferHistory.Execution.ofPrior
#print axioms Rep039.TransferHistory.Trace.ledger
#print axioms Rep039.TransferHistory.Trace.budget
#print axioms Rep039.Transfer.fixtures
#print axioms Rep039.TransferHistory.fixtures
