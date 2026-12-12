import GrossGenerated
import Inv32FloorCall
import Inv32Internal
import Inv32RejectionLinks
import Inv32Library
import Inv32FloorHoist

namespace Inv11.GrossExecution

open SolidCore.Solidity.Source Inv32Shapes
open Inv32FloorHoist (a0 a1 a2 ret)

set_option autoImplicit false
set_option maxRecDepth 32768
set_option maxHeartbeats 0

def checked := SolidCore.Solidity.TypeCheck.CheckedInput.contract SolidCore.Solidity.GrossGenerated.importedSourceUnit
  "SecurityPoolForkCoordinator"

private theorem checked_present : checked.toOption.isSome = true := by native_decide

def coordinator := checked.toOption.get checked_present
abbrev table := coordinator.core.table

theorem floorLink : Inv32FloorCall.FloorLinked table :=
  Inv32Internal.linkedOfCheck _ _ _ _ Inv32Bodies.Floor.shape (by native_decide)

theorem productLink : Inv32Internal.ProductLinked table :=
  Inv32Internal.linkedOfCheck _ _ _ _ Inv32Bodies.Mul512.shape (by native_decide)

private theorem helper {key : String} {ps rs : List Inv32Library.Scalar} {shape : Pattern Stmt}
    (sig : Inv32Library.metadataAt table key = some (ps, rs))
    (body : (Option_some shape).test ((table.lookup? key).map InternalFunction.body) = true) :
    Inv32Library.LinkAt table key ps rs shape.value :=
  Inv32Library.linkAt _ _ _ _ _ sig ((Option_some shape).sound _ body)

def rejectionLinks : Inv32Rejection.Links table :=
  ⟨productLink, floorLink,
    helper (shape := Inv32Bodies.ToUint.shape) (by native_decide) (by native_decide),
    helper (shape := Inv32Bodies.Ternary.shape) (by native_decide) (by native_decide),
    helper (shape := Inv32Bodies.Panic.shape) (by native_decide) (by native_decide)⟩

abbrev dst := "_sol_hoist_0"

private def Expr_index (base index : Pattern Expr) : Pattern Expr where
  value := .index base.value index.value
  test | .index b i => base.test b && index.test i | _ => false
  sound stmt h := by
    split at h
    · simp only [Bool.and_eq_true] at h
      rw [base.sound _ h.1, index.sound _ h.2]
    · contradiction

private def LValue_index (base : Pattern LValue) (index : Pattern Expr) : Pattern LValue where
  value := .index base.value index.value
  test | .index b i => base.test b && index.test i | _ => false
  sound stmt h := by
    split at h
    · simp only [Bool.and_eq_true] at h
      rw [base.sound _ h.1, index.sound _ h.2]
    · contradiction

private def BinaryOp_ne : Pattern BinaryOp where
  value := .ne
  test | .ne => true | _ => false
  sound op h := by cases op <;> first | rfl | contradiction

private def aliasPath (name target index : String) : Pattern Stmt where
  value := .storageAliasPath name target [.var index]
  test
    | .storageAliasPath n t [.var i] => decide (n = name ∧ t = target ∧ i = index)
    | _ => false
  sound stmt h := by
    split at h
    · obtain ⟨rfl, rfl, rfl⟩ := of_decide_eq_true h
      rfl
    · contradiction

def field (name : String) (offset : Nat) : Pattern Expr :=
  Expr_index (Expr_var (lit name)) (Expr_word (lit offset))

def clean (expr : Pattern Expr) : Pattern Expr := Expr_castOp CastKind_uintCleanup (lit 256) expr

def cashRead := clean (field "fork" 2)
def aggregateRead := clean (field "branch" 3)
def frozenRead := clean (field "fork" 1)

def grossCode : Pattern Stmt :=
  Stmt_block (seq [
    Stmt_varDecl Ty_uint256 (lit a0) (Option_some cashRead),
    Stmt_varDecl Ty_uint256 (lit a1) (Option_some aggregateRead),
    Stmt_varDecl Ty_uint256 (lit a2) (Option_some frozenRead),
    Stmt_varDecl Ty_uint256 (lit ret) Option_none,
    Stmt_captureReturn (lit [ret])
      (Stmt_internalCall (lit [ret]) (lit Inv32Bodies.Floor.key)
        (seq [Expr_var (lit a0), Expr_var (lit a1), Expr_var (lit a2)])),
    Stmt_assign (LValue_var (lit dst)) (Expr_var (lit ret))])

def cashRhs := clean (Expr_castOp CastKind_uintCast (lit 256) (Expr_var (lit dst)))

def cashWrite : Pattern Stmt :=
  Stmt_assign (LValue_index (LValue_var (lit "branch")) (Expr_word (lit 4))) cashRhs

def guardExpr := Expr_binary BinaryOp_ne frozenRead (Expr_word (lit 0))

def denominatorGuard : Pattern Stmt :=
  Stmt_requireStmt guardExpr
    (lit (some "Fork commitment missing"))

def updateExpr := Expr_assignment (Option_some BinaryOp_add)
  (Option_some (ValueCleanup_uint (lit 256))) (field "branch" 3)
  (Expr_var (lit "commitment"))

def commitmentUpdate : Pattern Stmt := Stmt_exprStmt updateExpr

private def cleanupParam (name : String) (width : Nat) : Pattern Stmt :=
  Stmt_assign (LValue_var (lit name))
    (Expr_castOp CastKind_uintCleanup (lit width) (Expr_var (lit name)))

def chooseShape : Pattern Stmt :=
  Stmt_block (seq [cleanupParam "source" 248, cleanupParam "child" 248,
    cleanupParam "commitment" 256,
    Stmt_block (seq [
      aliasPath "fork" "forks" "source",
      aliasPath "branch" "branches" "child",
      commitmentUpdate, denominatorGuard, Stmt_varDecl Ty_uint256 (lit dst) Option_none,
      grossCode, cashWrite])])

theorem chooseBody :
    (coordinator.core.findFunctionByName? "choose").map FunctionDef.body = some chooseShape.value :=
  (Option_some chooseShape).sound _ (by native_decide)

#print axioms floorLink
#print axioms productLink
#print axioms rejectionLinks
#print axioms chooseBody

end Inv11.GrossExecution
