import Inv39ChildMintSupply
import Inv39PublicMint
/-- Lean 4.36 records each `native_decide` or `bv_decide` evaluation as its own axiom asserting `e = true`. -/
private def nativeDecideAxiom (env : Lean.Environment) (name : Lean.Name) : Bool :=
  name.components.contains `_native &&
    (name.components.contains `native_decide || name.components.contains `bv_decide) &&
    match env.find? name with
    | some (.axiomInfo info) => info.type.isAppOfArity ``Eq 3 &&
        info.type.getArg! 0 == .const ``Bool [] && info.type.getArg! 2 == .const ``Bool.true []
    | _ => false

open Lean in
run_cmd
  let allowed := #[``propext, ``Classical.choice, ``Quot.sound]
  for theoremName in #[``Inv39.TraceEmbedding.childHeadroom,
      ``Inv39.TraceEmbedding.committedMintsFromGenesis,
      ``Inv39.TraceEmbedding.successful, ``Inv39.TraceEmbedding.mintCall_iff,
      ``Inv39.TraceEmbedding.successfulMints_sum, ``Inv39.TraceEmbedding.complete,
      ``Inv39.Child.publicMint, ``Inv39.UniversalGenesis.construct,
      ``Inv39.UniversalGenesis.deploymentBooks, ``Inv39.TraceEmbedding.checkedCoverage] do
    for dep in ← collectAxioms theoremName do
      unless allowed.contains dep || nativeDecideAxiom (← getEnv) dep do
        throwError "Unexpected INV-39 axiom {dep} in {theoremName}"
#print axioms Inv39.TraceEmbedding.childHeadroom
#print axioms Inv39.Child.publicMint
#print axioms Inv39.UniversalGenesis.construct
