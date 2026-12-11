import Inv08MainCheckpointHistory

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
  for name in #[``Inv08.MainHistory.Rep.previewReady,``Inv08.MainHistory.Rep.releaseReady,
      ``Inv08.MainHistory.Rep.releaseFields,``Inv08.MainHistory.PairRep.release,
      ``Inv08.MainHistory.PairRep.checkpoint,``Inv08.MainHistory.SelectorHistory.refines,
      ``Inv08.MainHistory.SelectorHistory.executed,``Inv08.MainHistory.SelectorHistory.frequency,
      ``Inv08.MainHistory.SelectorHistory.subdivisions,``Inv08.MainHistory.SelectorHistory.fullVesting,
      ``Inv08.MainHistory.SelectorHistory.verifiedFrequency] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current INV-08 history axiom {dep}"

#print axioms Inv08.MainHistory.SelectorHistory.verifiedFrequency
#print axioms Inv08.MainHistory.SelectorHistory.fullVesting
