import Qst01ClassifierFixtures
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
  for name in #[``Inv45.AllWordClassifier.boolOrRead,
      ``Inv45.AllWordClassifier.neWords,
      ``Inv45.AllWordClassifier.sumWord,
      ``Inv45.AllWordClassifier.malformedWord,
      ``Inv45.AllWordClassifier.nonInvalidExecution,
      ``Inv45.AllWordClassifier.nonInvalidCall,
      ``Inv45.AllWordClassifier.narrowWord,
      ``Inv45.AllWordClassifier.invalidDifferenceWord,
      ``Inv45.AllWordClassifier.invalidBoolWord,
      ``Inv45.AllWordClassifier.invalidReturnExecution,
      ``Inv45.AllWordClassifier.invalidExecution,
      ``Inv45.AllWordClassifier.invalidCall,
      ``Inv45.MalformedPublic.source,
      ``Inv45.MalformedPublic.metadata,
      ``Inv45.MalformedPublic.execution,
      ``Inv45.MalformedPublic.normalResult,
      ``Inv45.MalformedPublic.selectorCall,
      ``Inv45.MalformedPublic.reservedSelector,
      ``Inv45.MalformedPublic.highBitSelector,
      ``Inv45.MalformedPublic.invalidSelector,
      ``Inv45.MalformedPublic.scalarSelector,
      ``Qst01.scalarClassifierBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current scalar-classifier refinement axiom {dep}"
