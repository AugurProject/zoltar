import Qst01CompleteFixtures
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
  for name in #[``Inv45.MalformedPublic.categoricalExecution,
      ``Inv45.MalformedPublic.explicitResult,
      ``Inv45.MalformedPublic.explicitCall,
      ``Inv45.MalformedPublic.categoricalSelector,
      ``Inv45.MalformedPublic.completeSelector,
      ``Inv45.AllWordClassifier.reservedSlice,
      ``Inv45.AllWordClassifier.wordLayout,
      ``Inv45.AllWordClassifier.reservedClear,
      ``Inv45.AllWordClassifier.canonicalInvalid,
      ``Inv45.AllWordClassifier.canonicalTick,
      ``Inv45.AllWordClassifier.acceptedCases,
      ``Inv45.AllWordClassifier.scalarBoolean,
      ``Inv45.AllWordClassifier.zeroTicks,
      ``Inv45.MalformedPublic.zeroTickSelector,
      ``Qst01.completeClassifierBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current complete-classifier refinement axiom {dep}"
