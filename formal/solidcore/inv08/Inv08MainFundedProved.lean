import Inv08MainFundedFrequency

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
  for name in #[``Inv08.MainHistory.initializeSelector,``Inv08.MainHistory.Rep.fundingReady,
      ``Inv08.MainHistory.Rep.funding,``Inv08.MainHistory.PairRep.purchaseSelector,
      ``Inv08.MainHistory.PairRep.resolutionSelector,``Inv08.MainHistory.FundedHistory.represented,
      ``Inv08.MainHistory.FundedHistory.executed,``Inv08.MainHistory.checkpointFrequency,
      ``Inv08.MainHistory.fullVesting,``Inv08.MainHistory.retainedRemainder] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 funded-history axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Inv08.MainHistory.fundingBounds,``Inv08.MainHistory.runBalances] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure current INV-08 arithmetic axiom {dep}"

#print axioms Inv08.MainHistory.FundedHistory.executed
#print axioms Inv08.MainHistory.checkpointFrequency
#print axioms Inv08.MainHistory.fullVesting
#print axioms Inv08.MainHistory.retainedRemainder
