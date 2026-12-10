import Inv08MainSearchReads
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainIntegral
open MainExpiry

def twice (value : Pattern Expr) := clean (clean value)
def latestRate := indexP (indexP (memberP 5) (memberP 1)) (num 1)
def expiredRate := indexP (varP "expired") (num 1)
def expiredWeight := indexP (varP "expired") (num 2)
def value := twice (Expr_binary BinaryOp_add
  (twice (Expr_binary BinaryOp_mul
    (twice (Expr_binary BinaryOp_sub (clean latestRate) (clean expiredRate))) (wvar "timestamp")))
  (clean expiredWeight))
def aliasExpired : Pattern Stmt where
  value := .storageAliasFromPath "expired" "schedule" [.word 5,.var "expiredId"]
  test | .storageAliasFromPath "expired" "schedule" [.word 5,.var "expiredId"] => true | _ => false
  sound s h := by split at h <;> simp_all

def body := block [Stmt_skip,assign "timestamp" (Expiry.w48 "timestamp"),assign "expiredId" (Expiry.w48 "expiredId"),
  Stmt_skip,block [aliasExpired,ret value]]
abbrev key := "__internal__integral(?)#[SolidCore.Solidity.Ty.struct\n   { segments := [\"SecurityPoolCapitalFeeStreams\", \"Schedule\"] }\n   [SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.mapping\n      (SolidCore.Solidity.Ty.uint 48)\n      (SolidCore.Solidity.Ty.struct\n        { segments := [\"SecurityPoolCapitalFeeStreams\", \"Expiry\"] }\n        [SolidCore.Solidity.Ty.uint 48, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256])],\n SolidCore.Solidity.Ty.uint 48,\n SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv08.MainIntegral
