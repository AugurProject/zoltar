import Trading38InitGetterShape
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Trading38.Initializer
abbrev supplyRet := "_ret_totalSupply_0"
abbrev tmp := "_sol_hoist_0"
def fetch := block [decl supplyRet Option_none,
  Stmt_captureReturn (seq [lit supplyRet]) (Stmt_internalCall (seq [lit supplyRet]) (lit getterKey) List_nil),
  assign tmp (varP supplyRet)]
def initializedGuard := block [decl tmp Option_none,fetch,decl "#view45973" (Option_some (wvar tmp)),
  Stmt_requireStmt (Expr_binary BinaryOp_eq (wvar "#view45973") (num 0))
    (Option_some (lit "Already initialized"))]
end Trading38.Initializer
