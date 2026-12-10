import Inv03Bodies
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MulDiv
abbrev twice (v : Pattern Source.Expr) := clean (clean v)
abbrev op := Expr_binary
abbrev negBits := Expr_unary UnaryOp_bitNot
abbrev v := wvar
abbrev zero := num 0
abbrev one := num 1
def equalZero (e : Pattern Source.Expr) := op BinaryOp_eq e zero
def sub (x y : Pattern Source.Expr) := twice (op BinaryOp_sub x y)
def mul (x y : Pattern Source.Expr) := twice (op BinaryOp_mul x y)
def div (x y : Pattern Source.Expr) := twice (op BinaryOp_div x y)
def testWord (p : Pattern Source.Expr) := Expr_ternary p one zero
def guarded (dst : String) (test val : Pattern Source.Expr) :=
  Stmt_ifElse (equalZero test) (assign dst zero) (assign dst val)
def compound (dst : String) (method : Pattern Source.BinaryOp) (rhs : Pattern Source.Expr) :=
  Stmt_exprStmt (Expr_assignment (Option_some method) (Option_some (ValueCleanup_uint (lit 256))) (varP dst) rhs)
def guard (e : Pattern Source.Expr) (msg : String) := Stmt_requireStmt e (Option_some (lit msg))
end Inv45.MulDiv
