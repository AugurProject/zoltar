import Rep039DelegateFixtures
import Rep039TransferProved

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
  for name in #[``Rep039.Allowance.checked,``Rep039.Allowance.bound,``Rep039.Allowance.getLink,
      ``Rep039.Allowance.approveLink,``Rep039.Allowance.value,``Rep039.Allowance.resolve,
      ``Rep039.Allowance.assign,``Rep039.Allowance.getter,``Rep039.Allowance.getterCall,
      ``Rep039.Allowance.declaration,``Rep039.Allowance.approveBody,``Rep039.Allowance.spendChecked,
      ``Rep039.Allowance.spendBody,``Rep039.Allowance.spendCall,``Rep039.Allowance.framed,
      ``Rep039.Allowance.delegateBody,``Rep039.Allowance.delegateLink,``Rep039.Allowance.publicTransferFrom,
      ``Rep039.Allowance.publicDenied,``Rep039.Allowance.actualTransferFrom,
      ``Rep039.Allowance.selectorFound,``Rep039.Allowance.selectorEqualsName,``Rep039.Allowance.fixtures] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP delegated-transfer axiom {dep}"

#print axioms Rep039.Allowance.publicTransferFrom
#print axioms Rep039.Allowance.actualTransferFrom
#print axioms Rep039.Allowance.selectorEqualsName
#print axioms Rep039.Allowance.fixtures
