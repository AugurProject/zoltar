import Trading38SpendBooks
import Trading38SpendFixtures
import Trading38ApprovalSpendGuard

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
  for name in #[``Trading38.Allowance.spendingBoundaries,``Trading38.Allowance.spendCall,``Trading38.Allowance.deniedSpendCall,
      ``Trading38.Allowance.actualSpend,``Trading38.Allowance.publicLockDebitDenied,
      ``Trading38.Allowance.PublicApprovals.authorizationReadback,``Trading38.Allowance.PublicApprovals.noPositiveLockDebit] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP spending axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.AuthorizationHistory.fits,``Trading38.Allowance.spentBooks] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP spending axiom {dep}"

#print axioms Trading38.Allowance.actualSpend
#print axioms Trading38.Allowance.publicLockDebitDenied
#print axioms Trading38.Allowance.PublicApprovals.noPositiveLockDebit

#print axioms Trading38.Allowance.spendingBoundaries
