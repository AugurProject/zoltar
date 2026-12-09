import Inv32QuoteInShape
import Inv32CeilHoist
/-! Statement-level structure of main's generated `quoteExactOutput` body, checked by `rfl`. -/
open SolidCore.Solidity.Source Inv32Scalar Inv32Product Inv32QuoteExpr Inv32CompareValues Inv32FloorFastPath
  Inv32NewtonBody Inv32WideWords Inv32QuoteInShape
namespace Inv32QuoteOutShape

def remDecl := Stmt.varDecl .uint256 "remaining" (some (nonnegativeSub (w "reserveOut") (w "amountOut")).core)
def buyCall (q : String) := Stmt.block [temp a0 "reserveIn",temp a1 "reserveOut",temp a2 q,temp a3 "amountOut",
  temp a4 "factor",.varDecl .bool buyRet none,
  .captureReturn [buyRet] (.internalCall [buyRet] Inv32MainBodies.CanBuy.key [.var a0,.var a1,.var a2,.var a3,.var a4]),
  .assign (.var hoist) (.var buyRet)]
def overflowGuard := Stmt.block [.varDecl .bool hoist none,buyCall "maximum",
  .varDecl .bool "#view3660" (some (.var hoist)),.requireStmt (.var "#view3660") (some "Swap input exceeds uint256")]
def fastCond := Expr.binary .boolAnd (leF (w "reserveIn") (twice (divF (w "maximum") bps))).core
  (leF (w "remaining") (twice (divF (w "maximum") (w "factor")))).core
def ex := (twice (mulF (w "reserveIn") bps)).core
def ey := (w "amountOut").core
def ed := (twice (mulF (w "remaining") (w "factor"))).core
def fastBody := Stmt.block [.varDecl .uint256 hoist none,Inv32CeilHoist.code ex ey ed,
  .returnValues [(castCopy hoist).core]]
def fastStmt := Stmt.ifElse fastCond fastBody .skip
def lowDecl := Stmt.varDecl .uint256 "low" (some (.word 1))
def highDecl := Stmt.varDecl .uint256 "high" (some (w "maximum").core)
def midF := twice (addF (w "low") (twice (divF (twice (subF (w "high") (w "low"))) (literal 2))))
def midDecl := Stmt.varDecl .uint256 "midpoint" (some midF.core)
def choose := Stmt.ifElse (.var "#view3718") (.assign (.var "high") (w "midpoint").core)
  (.assign (.var "low") (twice (addF (w "midpoint") (literal 1))).core)
def decide' := Stmt.block [.varDecl .bool hoist none,buyCall "midpoint",
  .varDecl .bool "#view3718" (some (.var hoist)),choose]
def loopBody := Stmt.block [midDecl,decide']
def loop := Stmt.whileLoop (smaller "low" "high").core loopBody
def statements : List Stmt := [Inv32Guards.reservesGuard,Inv32QuoteGuard.output,Inv32QuoteGuard.fee,factorDecl,
  remDecl,maxDecl,overflowGuard,fastStmt,lowDecl,highDecl,loop,.returnValues [(w "low").core]]
theorem shape : Inv32MainBodies.QuoteOut.body = .block [cleanParam "reserveIn",cleanParam "reserveOut",
    cleanParam "amountOut",cleanParam "feeBps",.skip,.block statements] := by rfl

end Inv32QuoteOutShape
