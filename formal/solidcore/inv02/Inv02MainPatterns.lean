import Inv02MainWrappers

open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes

namespace Inv02.Main.Patterns

private def varP (name : String) := Expr_var (lit name)
private def number (value : Nat) := Expr_word (lit value)
private def cleaned := Expr_castOp CastKind_uintCleanup (lit 256)
private def word (name : String) := cleaned (varP name)
private def copied (name : String) := cleaned (Expr_castOp CastKind_uintCast (lit 256) (varP name))
private def blockP (xs : List (Pattern Source.Stmt)) := Stmt_block (seq xs)
private def decl (name : String) := Stmt_varDecl Ty_uint256 (lit name)
private def assign (name : String) := Stmt_assign (LValue_var (lit name))
private def param (name : String) := assign name (word name)
private def retP (value : Pattern Source.Expr) := Stmt_returnValues (seq [value])
private def constant (value : Nat) := Expr_ternary (number 1) (number value) (number value)

private def hoistP (dst ret key : String) (x y z : Pattern Source.Expr) :=
  let targets := seq [lit ret]
  blockP [decl arg0 (Option_some x), decl arg1 (Option_some y), decl arg2 (Option_some z),
    decl ret Option_none,
    Stmt_captureReturn targets (Stmt_internalCall targets (lit key) (seq [varP arg0, varP arg1, varP arg2])),
    assign dst (varP ret)]

def backedPattern := blockP [param "rep", param "multiplier", param "divisor", Stmt_skip,
  blockP [decl firstTmp Option_none,
    hoistP firstTmp Inv32FloorHoist.ret Inv32Bodies.Floor.key (word "rep") (constant 10000) (word "multiplier"),
    decl secondTmp Option_none,
    hoistP secondTmp Inv32FloorHoist.ret Inv32Bodies.Floor.key (copied firstTmp) (constant (10^18)) (word "divisor"),
    retP (copied secondTmp)]]

private def wrapperPattern (guarded : Bool) (ret key : String) (x y z : Pattern Source.Expr) :=
  blockP [param "rep", param "commitment", param "multiplier", Stmt_skip,
    blockP ((if guarded then [Stmt_ifElse
      (Expr_binary BinaryOp_eq (word "commitment") (number 0))
      (retP (cleaned (number (2^256-1)))) Stmt_skip] else []) ++
      [decl firstTmp Option_none, hoistP firstTmp ret key x y z, retP (word firstTmp)])]

def inversePattern := wrapperPattern true backedRet backedKey (word "rep") (word "multiplier") (word "commitment")
def harnessPattern := wrapperPattern false inverseRet inverseKey (word "rep") (word "commitment") (word "multiplier")

theorem backedValue : backedPattern.value = backedBody := rfl
theorem inverseValue : inversePattern.value = inverseBody := rfl
theorem harnessValue : harnessPattern.value = harnessBody := rfl

end Inv02.Main.Patterns
