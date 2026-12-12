import Inv08MainInitializeProved
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainFunding
open MainExpiry MainPreview
abbrev clockWord := MainCheckpoint.clockWord

def neOp := MainInitialize.neOp
def memberP := MainExpiry.memberP
def maximum (bits : Nat) := Expr_ternary (num 1)
  (clean (MainClone.convert 256 (num (2^bits-1)))) (clean (MainClone.convert 256 (num (2^bits-1))))
def timeGuard := MainClone.guard (Expr_binary BinaryOp_eq (clean (refField "releasedThrough"))
  (clean MainPublicRelease.blockTime)) "Checkpoint fees before funding"
def endGuard := MainClone.guard (Expr_binary BinaryOp_le
  (MainIntegral.twice (Expr_binary BinaryOp_add (clean (MainClone.convert 256 (refField "releasedThrough")))
    (clean (memberP 0)))) (maximum 48)) "Invalid fee duration"
def amountGuard := MainClone.guard (Expr_binary neOp (wvar "ethAmount") (num 0)) "Empty fee stream"
def outstanding := Stmt_exprStmt (Expr_assignment (Option_some BinaryOp_add)
  (Option_some (ValueCleanup_uint (lit 256))) (memberP 3) (varP "ethAmount"))
def budget := MainClone.guard (Expr_binary BinaryOp_le (clean (memberP 3)) (maximum 128))
  "Fee budget exceeds token domain"
def ending := Expiry.typed "end" (Expiry.twice (Expr_binary BinaryOp_add
  (Expiry.clean48 (refField "releasedThrough")) (Expiry.clean48 (memberP 0))))
def previousExpr := indexP (memberP 5) (Expiry.clean48 (memberP 1))
def tupleTy := Ty.tuple [.uint256,.uint256,.uint256]
def previous : Pattern Stmt where
  value := .memoryVarDecl tupleTy "previous" (some previousExpr.value)
  test | .memoryVarDecl (.tuple [.uint256,.uint256,.uint256]) "previous" (some e) => previousExpr.test e
       | _ => false
  sound s h := by
    split at h
    next e => rw [previousExpr.sound _ h];rfl
    next => contradiction

def prior (i : Nat) := indexP (varP "previous") (num i)
def different := Expr_binary neOp (Expiry.clean48 (prior 0)) (Expiry.w48 "end")
def increment : Pattern Stmt where
  value := .exprStmt (.incDec .add false (some (.uint 48)) (memberP 1).value)
  test | .exprStmt (.incDec .add false (some (.uint 48)) e) => (memberP 1).test e | _ => false
  sound s h := by
    split at h
    next e => rw [(memberP 1).sound _ h]
    next => contradiction

def appendId := Stmt_ifElse different increment Stmt_skip
def six (e : Pattern Expr) := clean (clean (clean (clean (clean (clean e)))))
def recordItems := seq [Expiry.uint48 (Expiry.uint48 (Expiry.w48 "end")),
  six (Expr_binary BinaryOp_add (clean (prior 1)) (wvar "ethAmount")),
  six (Expr_binary BinaryOp_add (clean (prior 2))
    (MainIntegral.twice (Expr_binary BinaryOp_mul (wvar "ethAmount") (wvar "end"))))]
def store : Pattern Stmt where
  value := .assign (.index (.index (.var "schedule") (.word 5)) (Expiry.clean48 (memberP 1)).value)
    (.tuple recordItems.value)
  test | .assign (.index (.index (.var "schedule") (.word 5)) i) (.tuple items) =>
        (Expiry.clean48 (memberP 1)).test i && recordItems.test items
       | _ => false
  sound s h := by
    split at h
    next i items =>
      simp only [Bool.and_eq_true] at h
      rw [(Expiry.clean48 (memberP 1)).sound _ h.1,recordItems.sound _ h.2]
    next => contradiction

def cursor := Stmt_exprStmt (Expr_assignment (Option_some BinaryOp_add)
  (Option_some (ValueCleanup_uint (lit 256))) (memberP 4)
  (MainIntegral.twice (Expr_binary BinaryOp_mul (wvar "ethAmount") (clean (refField "releasedThrough")))))
def aliasSchedule : Pattern Stmt :=
  ⟨.storageAliasPath "schedule" "schedules" [.var "kind"],
    fun | .storageAliasPath "schedule" "schedules" [.var "kind"]=>true | _=>false,
    by intro s h;split at h <;> simp_all⟩
def steps := [aliasSchedule,timeGuard,endGuard,amountGuard,outstanding,budget,ending,previous,appendId,store,cursor]
def captured := Stmt_captureReturn (seq []) (block steps)
def modifiers := block [MainCloneAuthority.callerGuard,captured]
def body := block [assign "kind" (Expr_castOp CastKind_uintCleanup (lit 8) (varP "kind")),
  assign "ethAmount" (wvar "ethAmount"),block [modifiers]]
abbrev key := "__internal_addStream(uint8,uint256)#[SolidCore.Solidity.Ty.uint 8, SolidCore.Solidity.Ty.uint 256]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

end Inv08.MainFunding
