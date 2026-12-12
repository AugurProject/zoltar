import Trading38LiquidityFixtures
import Trading38LiquidityEmbedding
import Trading38LiquidityLock
import Trading38LiquidityNoInit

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
  for name in #[``Trading38.actualWrappedMint,``Trading38.actualWrappedBurn,
      ``Trading38.actualMintPreserves,``Trading38.actualBurnPreserves,
      ``Trading38.LiquidityHistory.preserves,``Trading38.LiquidityHistory.physicalLocked,
      ``Trading38.LiquidityHistory.noPositiveLockDebit,``Trading38.LiquidityHistory.noReinitialization,
      ``Trading38.ContextHistory.liquidity,``Trading38.liquidityBoundaries] do
    for dep in ← collectAxioms name do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected current combined-liquidity-history axiom {dep}"

#print axioms Trading38.actualWrappedMint
#print axioms Trading38.actualWrappedBurn
#print axioms Trading38.LiquidityHistory.preserves
#print axioms Trading38.LiquidityHistory.physicalLocked
#print axioms Trading38.LiquidityHistory.noReinitialization
