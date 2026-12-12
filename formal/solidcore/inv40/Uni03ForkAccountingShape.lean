import Uni02ForkBody
import Uni03Accounting
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Uni03
abbrev model := Uni04.model

def fork? := model.core.findFunctionByName? "forkUniverse"
theorem forkPresent : fork?.isSome := by native_decide
def forkFn := fork?.get forkPresent
private def bodyTail? : Source.Stmt → Option (List Source.Stmt)
  | .block [_,_,_,.block steps] => some (steps.drop 23)
  | _ => none
def tail? := bodyTail? forkFn.body
theorem tailPresent : tail?.isSome := by native_decide
def tail := tail?.get tailPresent

def twice (p : Pattern Source.Expr) := clean (clean p)
def burnDivisor : Pattern Source.Expr where
  value := .immutable "forkBurnDivisor"
  test | .immutable "forkBurnDivisor" => true | _ => false
  sound s h := by split at h <;> simp_all

def lowerSupply := Stmt_exprStmt (Expr_assignment (Option_some BinaryOp_sub)
  (Option_some (ValueCleanup_uint (lit 256))) (varP "theoreticalSupplyAttoRep") (varP "forkThresholdAttoRep"))
def creditExpr := twice (Expr_binary BinaryOp_sub (wvar "forkThresholdAttoRep")
  (twice (Expr_binary BinaryOp_div (wvar "forkThresholdAttoRep") (clean burnDivisor))))
def snapshotExpr := twice (Expr_binary BinaryOp_add (wvar "theoreticalSupplyAttoRep") (wvar "migrationRepBalanceAttoRep"))
def program : Pattern Source.Stmt where
  value := .block [lowerSupply.value,
    (decl "migrationRepBalanceAttoRep" (Option_some creditExpr)).value,
    .assign (.storageIndex "childUniverseTheoreticalSupplySnapshotsAttoRep" (Uni04.u248 "universeId").value) snapshotExpr.value,
    .assign (.index (.index (.storageIndex "migrationRepBalances" .caller) (Uni04.u248 "universeId").value) (.word 0))
      (wvar "migrationRepBalanceAttoRep").value,
    .emitEvent "UniverseForked" [.caller,.var "universeId",.var "questionId",.env .blockTimestamp,
      .var "forkThresholdAttoRep",.var "migrationRepBalanceAttoRep",.var "theoreticalSupplyAttoRep"]]
  test
    | .block [.exprStmt (.assignment (some .sub) (some (.uint 256)) (.var "theoreticalSupplyAttoRep") (.var "forkThresholdAttoRep")),
        .varDecl .uint256 "migrationRepBalanceAttoRep" (some ce),
        .assign (.storageIndex "childUniverseTheoreticalSupplySnapshotsAttoRep" uid) se,
        .assign (.index (.index (.storageIndex "migrationRepBalances" .caller) uid2) (.word 0)) me,
        .emitEvent "UniverseForked" [.caller,.var "universeId",.var "questionId",.env .blockTimestamp,
          .var "forkThresholdAttoRep",.var "migrationRepBalanceAttoRep",.var "theoreticalSupplyAttoRep"]] =>
      creditExpr.test ce && (Uni04.u248 "universeId").test uid && snapshotExpr.test se &&
        (Uni04.u248 "universeId").test uid2 && (wvar "migrationRepBalanceAttoRep").test me
    | _ => false
  sound s h := by
    split at h
    next ce uid se uid2 me =>
      simp only [Bool.and_eq_true] at h
      rcases h with ⟨⟨⟨⟨hc,hu⟩,hs⟩,hu2⟩,hm⟩
      rw [creditExpr.sound ce hc,(Uni04.u248 "universeId").sound uid hu,snapshotExpr.sound se hs,
        (Uni04.u248 "universeId").sound uid2 hu2,(wvar "migrationRepBalanceAttoRep").sound me hm]
      rfl
    · contradiction

theorem source : Source.Stmt.block tail=program.value := program.sound _ (by native_decide)
#print axioms source
end Uni03
