import Inv08MainInitializeStorage
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainInitialize
open MainExpiry

def neOp : Pattern BinaryOp :=
  ⟨.ne,fun | .ne=>true | _=>false,by intro v h;split at h <;> simp_all⟩
def clockTarget : Pattern LValue :=
  ⟨.storage "releasedThrough",fun | .storage "releasedThrough"=>true | _=>false,
    by intro v h;split at h <;> simp_all⟩

def durationExpr : Pattern Expr where
  value := .index (.storageRead .element "schedules" [(MainPublicPreview.fixedIndex 0).value]) (.word 0)
  test | .index (.storageRead .element "schedules" [i]) (.word 0) => (MainPublicPreview.fixedIndex 0).test i
       | _ => false
  sound s h := by
    split at h
    next i => rw [(MainPublicPreview.fixedIndex 0).sound _ h]
    next => contradiction

def target (i : Nat) : Pattern LValue where
  value := .index (.storageIndex "schedules" (.ternary (.word 1) (.castOp .uintCast 8 (.word i))
    (.castOp .uintCast 8 (.word i)))) (.word 0)
  test | .index (.storageIndex "schedules" (.ternary (.word 1) (.castOp .uintCast 8 (.word a))
      (.castOp .uintCast 8 (.word b)))) (.word 0) => a==i && b==i
       | _ => false
  sound s h := by
    split at h
    next a b => simp only [Bool.and_eq_true,beq_iff_eq] at h; rcases h with ⟨rfl,rfl⟩; rfl
    next => contradiction

def emptyCheck := block [Expiry.typed "#read486" (Expiry.clean48 durationExpr),
  Stmt_requireStmt (Expr_binary BinaryOp_eq (Expiry.w48 "#read486") (Expiry.uint48 (num 0)))
    (Option_some (lit "Fee streams initialized"))]
def positiveCheck := Stmt_requireStmt (Expr_binary BinaryOp_boolAnd
  (Expr_binary neOp (Expiry.w48 "purchaseFeePeriod") (Expiry.uint48 (num 0)))
  (Expr_binary neOp (Expiry.w48 "resolutionFeePeriod") (Expiry.uint48 (num 0))))
  (Option_some (lit "Invalid fee duration"))
def setClock := Stmt_assign clockTarget
  (Expiry.uint48 (Expiry.uint48 (Expiry.w48 MainCheckpoint.hoist)))
def steps := [emptyCheck,positiveCheck,
  Stmt_assign (target 0) (Expiry.w48 "purchaseFeePeriod"),
  Stmt_assign (target 1) (Expiry.w48 "resolutionFeePeriod"),
  decl MainCheckpoint.hoist Option_none,MainCheckpoint.castSetup,setClock]
def captured := Stmt_captureReturn (seq []) (block steps)
def modifiers := block [MainCloneAuthority.callerGuard,captured]
def body := block [assign "purchaseFeePeriod" (Expiry.w48 "purchaseFeePeriod"),
  assign "resolutionFeePeriod" (Expiry.w48 "resolutionFeePeriod"),block [modifiers]]
abbrev key := "__internal_initialize(uint48,uint48)#[SolidCore.Solidity.Ty.uint 48, SolidCore.Solidity.Ty.uint 48]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present
theorem source : fn.body=body.value := body.sound _ (by native_decide)

end Inv08.MainInitialize
