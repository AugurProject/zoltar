import CommittedExamples
import Catalogue
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound, ``Lean.ofReduceBool, ``Lean.trustCompiler]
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
      unless allowed.contains dependency do
        throwError "Unexpected axiom {dependency} in {root}"
    logInfo m!"{root}: {dependencies}"
