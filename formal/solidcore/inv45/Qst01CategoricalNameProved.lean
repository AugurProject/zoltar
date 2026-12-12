import Qst01CategoricalNameFixtures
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
  for name in #[``Inv45.CategoricalName.labelResolution,
      ``Inv45.CategoricalName.labelStorage,
      ``Inv45.CategoricalName.indexReads,
      ``Inv45.CategoricalName.labelEval,
      ``Inv45.CategoricalName.branchExecution,
      ``Inv45.CategoricalName.execution,
      ``Inv45.CategoricalName.selector,
      ``Inv45.CategoricalName.malformedExactly,
      ``Inv45.CategoricalName.publicCoherence,
      ``Qst01.categoricalNameBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current categorical-name coherence axiom {dep}"
