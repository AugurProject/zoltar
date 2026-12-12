import Inv03Bodies
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Trading38.Update
private def header (name : String) : Pattern Expr :=
  ⟨.storage name,fun | .storageRead .header n [] => n==name | _=>false,
    by intro x h;split at h <;> simp_all [Expr.storage]⟩
private def supplyOp (op : Pattern BinaryOp) (field varName : String) :=
  Expr_assignment (Option_some op) (Option_some (ValueCleanup_uint (lit 256))) (header field) (varP varName)
def balanceAt (arg : String) : Pattern Expr :=
  ⟨.storageRead .element "_balances" [.var arg],
    fun | .storageRead .element "_balances" [.var a] => a==arg | _ => false,
    by intro x h; split at h <;> simp_all⟩
def targetAt (arg : String) : Pattern LValue :=
  ⟨.storageIndex "_balances" (.var arg),fun | .storageIndex "_balances" (.var a) => a==arg | _ => false,
    by intro x h; split at h <;> simp_all⟩
def reject : Pattern Stmt := ⟨.revertError (some "ERC20 transfer amount exceeds sender balance"),
  fun | .revertError (some "ERC20 transfer amount exceeds sender balance") => true | _ => false,
  by intro x h; split at h <;> simp_all⟩
def transferEvent : Pattern Stmt := ⟨.emitEvent "Transfer" [.var "from",.var "to",.var "value"],
  fun | .emitEvent "Transfer" [.var "from",.var "to",.var "value"] => true | _ => false,
  by intro x h; split at h <;> simp_all⟩
def cond (arg : String) := Expr_binary BinaryOp_eq (varP arg) (num 0)
def subBalance := clean (clean (Expr_binary BinaryOp_sub (wvar "fromBalance") (wvar "value")))
def insufficient := Expr_binary BinaryOp_lt (wvar "fromBalance") (wvar "value")
def debit := block [decl "fromBalance" (Option_some (clean (balanceAt "from"))),
  Stmt_ifElse insufficient (block [reject]) Stmt_skip,
  Stmt_unchecked (block [Stmt_assign (targetAt "from") subBalance])]
def creditExpr := Expr_assignment (Option_some BinaryOp_add) (Option_some (ValueCleanup_uint (lit 256)))
  (balanceAt "to") (varP "value")
def credit := block [Stmt_unchecked (block [Stmt_exprStmt creditExpr])]
def mint := block [Stmt_exprStmt (supplyOp BinaryOp_add "_totalSupply" "value")]
def burn := block [Stmt_unchecked (block [Stmt_exprStmt (supplyOp BinaryOp_sub "_totalSupply" "value")])]
def fromStep := Stmt_ifElse (cond "from") mint debit
def toStep := Stmt_ifElse (cond "to") burn credit
def body := block [Stmt_skip,Stmt_skip,param "value",block [fromStep,toStep,transferEvent]]
end Trading38.Update
