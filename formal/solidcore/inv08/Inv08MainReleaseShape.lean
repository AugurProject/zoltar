import Inv08MainPreviewCall
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainRelease
open MainExpiry MainPreview

abbrev p0 := "_ret__preview_0"
abbrev p1 := "_ret__preview_1"
def preview := block [aliasRef a0 "schedule",Expiry.typed a1 (Expiry.w48 "until"),decl p0 Option_none,decl p1 Option_none,
  callCaptured MainPreview.key [p0,p1] [a0,a1],assign "ethAmount" (varP p0),assign "expiredId" (varP p1)]
def increment := MainIntegral.twice (Expr_binary BinaryOp_mul (wvar "ethAmount") (clean (memberP 0)))
def credit := Stmt_exprStmt (Expr_assignment (Option_some BinaryOp_add) (Option_some (ValueCleanup_uint (lit 256))) (memberP 4) increment)
def debit := Stmt_exprStmt (Expr_assignment (Option_some BinaryOp_sub) (Option_some (ValueCleanup_uint (lit 256))) (memberP 3) (varP "ethAmount"))
def settled : Pattern LValue where
  value := .index (.var "schedule") (.word 2)
  test | .index (.var "schedule") (.word 2) => true | _ => false
  sound s h := by split at h <;> simp_all

def record := Stmt_assign settled (Expiry.w48 "expiredId")
def steps := [decl "expiredId" Option_none,preview,credit,debit,record]
def body := block [Stmt_skip,assign "until" (Expiry.w48 "until"),Stmt_skip,block steps]
abbrev key := "__internal__release(?)#[SolidCore.Solidity.Ty.struct\n   { segments := [\"SecurityPoolCapitalFeeStreams\", \"Schedule\"] }\n   [SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 48,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.uint 256,\n    SolidCore.Solidity.Ty.mapping\n      (SolidCore.Solidity.Ty.uint 48)\n      (SolidCore.Solidity.Ty.struct\n        { segments := [\"SecurityPoolCapitalFeeStreams\", \"Expiry\"] }\n        [SolidCore.Solidity.Ty.uint 48, SolidCore.Solidity.Ty.uint 256, SolidCore.Solidity.Ty.uint 256])],\n SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)
end Inv08.MainRelease
