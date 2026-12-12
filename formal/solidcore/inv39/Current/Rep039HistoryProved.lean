import Rep039HistoryFixtures
import Rep039MintProved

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
  for name in #[``Rep039.RejectedERC20.lacking,``Rep039.RejectedERC20.insufficientFunds,
      ``Rep039.RejectedERC20.updateRejected,``Rep039.RejectedERC20.failedUpdateCall,
      ``Rep039.RejectedMotion.invokeFailedUpdate,``Rep039.RejectedMotion.rejectedMovement,
      ``Rep039.RejectedMotion.rejectedCall,``Rep039.Burn.wrapRejected,``Rep039.Burn.dispatchRejected,
      ``Rep039.Burn.goRejected,``Rep039.Burn.rejectedBurn,``Rep039.Burn.successfulBurn,
      ``Rep039.Mint.goZero,``Rep039.Mint.zeroRejected,``Rep039.Mint.successfulMint,
      ``Rep039.History.Call.linked,``Rep039.History.Execution.linked,``Rep039.History.mintBudget,
      ``Rep039.History.record,``Rep039.History.trace,``Rep039.History.Trace.ledger,
      ``Rep039.History.Trace.budget,``Rep039.History.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP call-history axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Rep039.Rollback.body,``Rep039.Rollback.mapped,``Rep039.Rollback.call,``Inv39.accountingHistory] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure current REP rollback/history axiom {dep}"

#print axioms Rep039.Rollback.call
#print axioms Rep039.History.mintBudget
#print axioms Rep039.History.Trace.ledger
#print axioms Rep039.History.Trace.budget
#print axioms Rep039.History.fixtures
