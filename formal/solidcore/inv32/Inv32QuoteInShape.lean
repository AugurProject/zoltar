import Inv32CanBuyExec
/-! Statement-level structure of main's generated `quoteExactInput` body, checked by `rfl`. -/
open SolidCore.Solidity.Source Inv32Scalar Inv32Product Inv32QuoteExpr Inv32CompareValues Inv32FloorFastPath
  Inv32NewtonBody Inv32WideWords
namespace Inv32QuoteInShape

abbrev MAX : Nat := 115792089237316195423570985008687907853269984665640564039457584007913129639935
abbrev hoist := "_sol_hoist_0"
abbrev a0 := "_ic_arg_0"
abbrev a1 := "_ic_arg_1"
abbrev a2 := "_ic_arg_2"
abbrev a3 := "_ic_arg_3"
abbrev a4 := "_ic_arg_4"
abbrev floorRet := "_ret___library_Math_mulDiv_0"
abbrev buyRet := "_ret___library_TwoWayConstantProductMath__canBuy_0"
def divF := Inv32FloorNarrow.divF
def leF := Inv32WideGuards.leF
def temp := Inv32FloorStart.temp
def requirePositive (s msg : String) := Stmt.requireStmt (positive s).core (some msg)

def factorDecl := Stmt.varDecl .uint256 "factor" (some (nonnegativeSub bps (w "feeBps")).core)
def maxDecl := Stmt.varDecl .uint256 "maximum" (some (clean (literal MAX)).core)
def fastCond := Expr.binary .boolAnd (leF (w "amountIn") (twice (divF (w "maximum") (w "factor")))).core
  (leF (w "reserveIn") (twice (divF (w "maximum") bps))).core
def adjDecl := Stmt.varDecl .uint256 "adjusted" (some (twice (mulF (w "amountIn") (w "factor"))).core)
def srDecl := Stmt.varDecl .uint256 "scaledReserve" (some (twice (mulF (w "reserveIn") bps)).core)
def innerCond := (leF (w "adjusted") (twice (subF (w "maximum") (w "scaledReserve")))).core
def floorCall := Stmt.block [temp a0 "reserveOut",temp a1 "adjusted",
  .varDecl .uint256 a2 (some (add "scaledReserve" "adjusted").core),.varDecl .uint256 floorRet none,
  .captureReturn [floorRet] (.internalCall [floorRet] Inv32Bodies.Floor.key [.var a0,.var a1,.var a2]),
  .assign (.var hoist) (.var floorRet)]
def fastBody := Stmt.block [.varDecl .uint256 hoist none,floorCall,
  .assign (.var "amountOut") (castCopy hoist).core,
  .requireStmt (positive "amountOut").core (some "Insufficient output"),.returnValues [(w "amountOut").core]]
def fastStmt := Stmt.ifElse fastCond (.block [adjDecl,srDecl,.ifElse innerCond fastBody .skip]) .skip
def highDecl := Stmt.varDecl .uint256 "high" (some (nonnegativeSub (w "reserveOut") (literal 1)).core)
def midF := twice (addF (twice (addF (w "low") (twice (divF (twice (subF (w "high") (w "low"))) (literal 2)))))
  (literal 1))
def midDecl := Stmt.varDecl .uint256 "midpoint" (some midF.core)
def buyCall := Stmt.block [temp a0 "reserveIn",temp a1 "reserveOut",temp a2 "amountIn",temp a3 "midpoint",
  temp a4 "factor",.varDecl .bool buyRet none,
  .captureReturn [buyRet] (.internalCall [buyRet] Inv32MainBodies.CanBuy.key [.var a0,.var a1,.var a2,.var a3,.var a4]),
  .assign (.var hoist) (.var buyRet)]
def choose (view : String) := Stmt.ifElse (.var view) (.assign (.var "low") (w "midpoint").core)
  (.assign (.var "high") (nonnegativeSub (w "midpoint") (literal 1)).core)
def decide' (view : String) := Stmt.block [.varDecl .bool hoist none,buyCall,
  .varDecl .bool view (some (.var hoist)),choose view]
def loopBody := Stmt.block [midDecl,decide' "#view3567"]
def loop := Stmt.whileLoop (smaller "low" "high").core loopBody
def statements : List Stmt := [Inv32Guards.reservesGuard,requirePositive "amountIn" "Input is zero",
  Inv32QuoteGuard.fee,factorDecl,maxDecl,fastStmt,.varDecl .uint256 "low" none,highDecl,loop,
  requirePositive "low" "Insufficient output",.returnValues [(w "low").core]]
theorem shape : Inv32MainBodies.QuoteIn.body = .block [cleanParam "reserveIn",cleanParam "reserveOut",
    cleanParam "amountIn",cleanParam "feeBps",.skip,.block statements] := by rfl

end Inv32QuoteInShape
