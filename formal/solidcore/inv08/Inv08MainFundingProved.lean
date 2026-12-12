import Inv08MainFundingSelector
import Inv08MainFundingCall
import Inv08MainFundingFixtures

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
  for name in #[``Inv08.MainFunding.execute,``Inv08.MainFunding.call,
      ``Inv08.MainFunding.selectorCallWithContext,``Inv08.MainFunding.previousSetup,
      ``Inv08.MainFunding.countFields,``Inv08.MainFunding.appendRuns,``Inv08.MainFunding.storeTuple,
      ``Inv08.MainFunding.boundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 funding axiom {dep}"

#print axioms Inv08.MainFunding.selectorCallWithContext
#print axioms Inv08.MainFunding.countFields
#print axioms Inv08.MainFunding.boundaries
