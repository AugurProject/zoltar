import Inv40MainGetter
import Inv32Shapes

set_option autoImplicit false

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes

namespace Inv40.Main.Patterns

private def varP (name : String) := Expr_var (lit name)
private def number (value : Nat) := Expr_word (lit value)
private def clean (width : Nat) := Expr_castOp CastKind_uintCleanup (lit width)
private def word (name : String) := clean 256 (varP name)
private def blockP (xs : List (Pattern Source.Stmt)) := Stmt_block (seq xs)
private def assign (name : String) := Stmt_assign (LValue_var (lit name))
private def decl (name : String) := Stmt_varDecl Ty_uint256 (lit name)
private def retP (value : Pattern Source.Expr) := Stmt_returnValues (seq [value])
private def param (name : String) := assign name (word name)

private def immutable : Pattern Source.Expr where
  value := .immutable "forkThresholdDivisor"
  test | .immutable name => name == "forkThresholdDivisor" | _ => false
  sound value checked := by
    split at checked
    · simp_all
    · contradiction

private def operation (op : Pattern Source.BinaryOp) (x y : Pattern Source.Expr) :=
  clean 256 (clean 256 (Expr_binary op x y))

private def forkAnswer :=
  let supply := word "theoreticalSupplyAttoRep"
  let divisor := clean 256 immutable
  operation BinaryOp_add (operation BinaryOp_div supply divisor)
    (Expr_ternary (Expr_binary BinaryOp_eq (operation BinaryOp_mod supply divisor) (number 0))
      (number 0) (number 1))

private def halfAnswer :=
  let threshold := word "forkThresholdAttoRep"
  operation BinaryOp_add (operation BinaryOp_div threshold (number 2))
    (operation BinaryOp_mod threshold (number 2))

def arithmeticPattern (g : Getter) :=
  blockP [param g.slot, Stmt_skip,
    blockP [retP (match g with | .forkThreshold => forkAnswer | .nonDecisionThreshold => halfAnswer)]]

theorem arithmeticValue (g : Getter) : (arithmeticPattern g).value = arithmeticBody g := by
  cases g <;> rfl

private def hoist (dst ret key : String) (input : Pattern Source.Expr) :=
  let targets := seq [lit ret]
  blockP [decl Inv32OneArg.argName (Option_some input), decl ret Option_none,
    Stmt_captureReturn targets
      (Stmt_internalCall targets (lit key) (seq [varP Inv32OneArg.argName])),
    assign dst (varP ret)]

def getterPattern := blockP [assign "universeId" (clean 248 (varP "universeId")), Stmt_skip,
  blockP [blockP [decl firstTmp Option_none,
    hoist firstTmp supplyRet supplyKey (clean 248 (varP "universeId")),
    decl viewName (Option_some (word firstTmp)), decl firstTmp Option_none,
    hoist firstTmp helperRet helperKey (word viewName), retP (word firstTmp)]]]

theorem getterValue : getterPattern.value = getterBody := rfl

end Inv40.Main.Patterns
