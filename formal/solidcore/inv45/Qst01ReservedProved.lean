import Qst01ReservedFixtures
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
  for name in #[``Inv45.AllWordClassifier.reservedWord,``Inv45.AllWordClassifier.invalidWord,
      ``Inv45.AllWordClassifier.firstWord,``Inv45.AllWordClassifier.secondWord,
      ``Inv45.AllWordClassifier.partSumFits,``Inv45.AllWordClassifier.reservedExecution,
      ``Inv45.AllWordClassifier.reservedCall,``Inv45.ReservedGetter.classifyReserved,
      ``Inv45.ReservedGetter.execution,``Inv45.ReservedGetter.selector,``Qst01.reservedPublicBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current reserved-bit refinement axiom {dep}"
