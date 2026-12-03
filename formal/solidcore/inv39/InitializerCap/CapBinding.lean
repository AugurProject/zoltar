import Inv39Public
import Inv39Authority
import Inv39MarkerExecution
import Inv39MarkerSuffix

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
open Inv39.Init.Marker Inv39.Init.Marker.ActualSuffix
namespace Inv39.InitializerCap

def keyExpr : Source.Expr := .castOp .uintCleanup 248 (.var "universeId_")
def keyStore : Source.Stmt := .assign (.storage "universeId") keyExpr

def metadataTail : List Source.Stmt := value.take 6 ++ value.drop 7

def initializeBody : Source.Stmt := .block [
  Init.Repeat.cleanup 248 "universeId_",
  Init.Repeat.cleanup 256 "totalTheoreticalSupplyAttoRep_",
  Init.Repeat.cleanup 256 "repNumber_",
  .block [.block [authorityGuard, .captureReturn [] (.block (keyStore :: repStore :: metadataTail))]]]

private def tailMatches : List Source.Stmt → Bool
  | [
        .memoryVarDecl .bytesCalldata "_sol_hoist_0" none,
        .block [.varDecl .uint256 "_ic_arg_0" (some (.castOp .uintCleanup 256 (.var "repNumber_"))),
          .memoryVarDecl .bytesCalldata "_ret___library_DecimalStrings_toString_0" none,
          .captureReturn ["_ret___library_DecimalStrings_toString_0"]
            (.internalCall ["_ret___library_DecimalStrings_toString_0"]
              "__internal___library_DecimalStrings_toString(uint256)#[SolidCore.Solidity.Ty.uint 256]" [.var "_ic_arg_0"]),
          .assign (.var "_sol_hoist_0") (.var "_ret___library_DecimalStrings_toString_0")],
        .memoryVarDecl .bytesCalldata "number" (some (.var "_sol_hoist_0")),
        .assign (.storage "_name") (.encode .packed none [0,0] [.bytesCalldata,.bytesCalldata]
          [.byteArray [65,117,103,117,114,32,82,101,112,117,116,97,116,105,111,110,32],.var "number"]),
        .assign (.storage "_symbol") (.encode .packed none [0,0] [.bytesCalldata,.bytesCalldata]
          [.byteArray [82,69,80],.var "number"]),
        .assign (.storage "totalTheoreticalSupplyAttoRep") (.castOp .uintCleanup 256 (.var "totalTheoreticalSupplyAttoRep_")),
        .emitEvent "ReputationTokenInitialized" [.var "universeId_",.var "repNumber_",
          .storageRead .load "_name" [],.storageRead .load "_symbol" [],.var "totalTheoreticalSupplyAttoRep_"]] => true
  | _ => false

private theorem tailMatchesSound (ss : List Source.Stmt) (matched : tailMatches ss = true) :
    ss = metadataTail := by
  unfold tailMatches at matched
  split at matched <;> first | rfl | contradiction

private def bodyMatches : Source.Stmt → Bool
  | .block [
    .assign (.var "universeId_") (.castOp .uintCleanup 248 (.var "universeId_")),
    .assign (.var "totalTheoreticalSupplyAttoRep_") (.castOp .uintCleanup 256 (.var "totalTheoreticalSupplyAttoRep_")),
    .assign (.var "repNumber_") (.castOp .uintCleanup 256 (.var "repNumber_")),
    .block [.block [
      .requireStmt (.binary .eq .caller (.immutable "zoltar")) (some "ReputationToken caller must be the Zoltar contract"),
      .captureReturn [] (.block (
        .assign (.storage "universeId") (.castOp .uintCleanup 248 (.var "universeId_")) ::
        .assign (.storage "repNumber") (.castOp .uintCleanup 256 (.var "repNumber_")) :: rest))]]] => tailMatches rest
  | _ => false

private theorem matchesSound (s : Source.Stmt) (matched : bodyMatches s = true) : s = initializeBody := by
  unfold bodyMatches at matched
  split at matched
  · rw [tailMatchesSound _ matched]
    rfl
  · contradiction

private theorem bodyCertificate :
    ((model.core.findFunctionByName? "initialize").map fun f => bodyMatches f.body) = some true := by
  native_decide

theorem initializeBinding : ∃ f, model.core.findFunctionByName? "initialize" = some f ∧
    f.params = Init.params ∧ f.returns = [] ∧ f.body = initializeBody := by
  obtain ⟨f,found,params,returns,_⟩ := Init.linked
  have check := bodyCertificate
  rw [found] at check
  exact ⟨f,found,params,returns,matchesSound _ (Option.some.inj check)⟩

end Inv39.InitializerCap
