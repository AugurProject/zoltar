import Rep039MintFixtures
import Rep039MintNecessity
import Rep039Capacity
import Rep039BurnProved

namespace Rep039.Mint
theorem standaloneInput : SolidCore.Solidity.Inv39Generated.importedSourceName="contracts/ReputationToken.sol" := rfl
end Rep039.Mint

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
  for name in #[``Rep039.Mint.linked,``Rep039.Mint.internalGetter,``Rep039.Mint.getterCall,
      ``Rep039.Mint.fetchRun,``Rep039.Mint.sumRead,``Rep039.Mint.capRead,``Rep039.Mint.guardRun,
      ``Rep039.Mint.goRun,``Rep039.Mint.mintEffects,``Rep039.Mint.wrapAuthorized,
      ``Rep039.Mint.publicMint,``Rep039.Mint.publicMintBoth,``Rep039.Mint.selectorFound,
      ``Rep039.Mint.publicSelector,``Rep039.Mint.fixtures,``Rep039.Mint.guardReject,
      ``Rep039.Mint.sumOverflows,``Rep039.Mint.guardOverflow,``Rep039.Mint.aboveCap,
      ``Rep039.Mint.capGuardNecessary,``Rep039.Capacity.mint,``Rep039.Capacity.burn] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current REP mint/capacity axiom {dep}"

open Lean in
run_cmd
  let allowed := #[``propext,``Classical.choice,``Quot.sound]
  for name in #[``Rep039.Mint.resolve,``Rep039.Mint.standaloneInput,
      ``Rep039.Capacity.mintArithmetic,``Rep039.Capacity.burnArithmetic] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep do
        throwError "Unexpected pure current REP mint/capacity axiom {dep}"

#print axioms Rep039.Mint.capGuardNecessary
#print axioms Rep039.Capacity.mint
#print axioms Rep039.Capacity.burn
#print axioms Rep039.Mint.fixtures
