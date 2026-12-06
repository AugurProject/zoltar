import CommittedExamples
import Catalogue
import Lean.Util.CollectAxioms

/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd do
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for root in [``Inv39.CommittedWrites.committedHeadroom, ``Inv39.CommittedWrites.twoChildrenRefine,
      ``Inv39.CommittedWrites.currentPublicExamples, ``Inv39.CommittedWrites.separateMintTallies,
      ``Inv39.CommittedWrites.catalogueMatchesChecked, ``Inv39.CommittedWrites.updateStorage,
      ``Inv39.CommittedWrites.initializerRecords, ``Inv39.balanceLayout,
      ``Inv39.CommittedWrites.WordStep.creationNotFactory, ``Inv39.CommittedWrites.ConstructorExit.books,
      ``Inv39.CommittedWrites.rejectedInstalls, ``Inv39.CommittedWrites.rejectsWrongInvocationReceiver,
      ``Inv39.CommittedWrites.rejectsOverlappingAuxiliary, ``Inv39.CommittedWrites.burnExample, ``Inv39.CommittedWrites.fourTransferEdges,
      ``Inv39.CommittedWrites.rejectsConsumedAuthorization] do
    let dependencies ← collectAxioms root
    for dependency in dependencies do
      unless allowed.contains dependency || nativeDecideAxiom (← getEnv) dependency do
        throwError "Unexpected axiom {dependency} in {root}"
    logInfo m!"{root}: {dependencies}"
