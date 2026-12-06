import InstallExample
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
  let expected : Array Name := #[``propext, ``Classical.choice, ``Quot.sound]
  for root in [``Inv39.InitializerCap.initializeBinding, ``Inv39.InitializerCap.publicPrefix, ``Inv39.InitializerCap.suffixStorage,
      ``Inv39.InitializerCap.publicStorage, ``Inv39.InitializerCap.publicCap,
      ``Inv39.InitializerCap.checkedInitializer, ``Inv39.InitializerCap.constructorInitializer,
      ``Inv39.InitializerCap.checkedInstall, ``Inv39.CommittedWrites.installedParentCap, ``Inv39.CommittedWrites.catalogueMatchesChecked,
      ``Inv39.CommittedWrites.committedHeadroom] do
    let dependencies ← collectAxioms root
    for dependency in dependencies do
      unless expected.contains dependency || nativeDecideAxiom (← getEnv) dependency do
        throwError "Unexpected axiom {dependency} in {root}"
    for dependency in expected do
      unless dependencies.contains dependency do
        throwError "Missing expected axiom {dependency} in {root}"
    unless dependencies.any (nativeDecideAxiom (← getEnv)) do
      throwError "Missing expected native evaluation axiom in {root}"
    logInfo m!"{root}: {dependencies}"
