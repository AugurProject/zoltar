import InstallExample
import Catalogue
import Lean.Util.CollectAxioms

open Lean in
run_cmd do
  let expected : Array Name := #[``propext, ``Classical.choice, ``Quot.sound, ``Lean.ofReduceBool, ``Lean.trustCompiler]
  for root in [``Inv39.InitializerCap.initializeBinding, ``Inv39.InitializerCap.publicPrefix, ``Inv39.InitializerCap.suffixStorage,
      ``Inv39.InitializerCap.publicStorage, ``Inv39.InitializerCap.publicCap,
      ``Inv39.InitializerCap.checkedInitializer, ``Inv39.InitializerCap.constructorInitializer,
      ``Inv39.InitializerCap.checkedInstall, ``Inv39.CommittedWrites.installedParentCap, ``Inv39.CommittedWrites.catalogueMatchesChecked,
      ``Inv39.CommittedWrites.committedHeadroom] do
    let dependencies ← collectAxioms root
    for dependency in dependencies do
      unless expected.contains dependency do
        throwError "Unexpected axiom {dependency} in {root}"
    for dependency in expected do
      unless dependencies.contains dependency do
        throwError "Missing expected axiom {dependency} in {root}"
    logInfo m!"{root}: {dependencies}"
