import Trading38ApprovalLock
import Trading38AllowanceGetter
import Trading38ApprovalFixtures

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
  for name in #[``Trading38.Allowance.bound,``Trading38.Allowance.checked,``Trading38.Allowance.spendChecked,
      ``Trading38.Allowance.approveChecked,``Trading38.Allowance.getterCall,
      ``Trading38.Allowance.approvalBoundaries,``Trading38.Allowance.unrestrictedCallerWitness,``Trading38.Allowance.approveCall,``Trading38.Allowance.approve3Call,
      ``Trading38.Allowance.actualApproval,``Trading38.Allowance.publicApprovalBooks,
      ``Trading38.Allowance.PublicApprovals.preserves,``Trading38.Allowance.PublicApprovals.locked] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current LP allowance axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Trading38.Allowance.replacedBooks,``Trading38.Allowance.representedLockZero] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure LP allowance axiom {dep}"

#print axioms Trading38.Allowance.approveCall
#print axioms Trading38.Allowance.actualApproval
#print axioms Trading38.Allowance.publicApprovalBooks
#print axioms Trading38.Allowance.PublicApprovals.preserves

#print axioms Trading38.Allowance.approvalBoundaries
#print axioms Trading38.Allowance.unrestrictedCallerWitness

#print axioms Trading38.Allowance.PublicApprovals.locked
