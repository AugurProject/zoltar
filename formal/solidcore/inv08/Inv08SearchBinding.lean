import Inv08Model
import Inv03Bodies
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Expiry
/-- Function-table key of the generated `_expired(uint48)`. -/
def key := "__internal__expired(uint48)#[SolidCore.Solidity.Ty.uint 48]"
/-- Expression pattern under a 48-bit cleanup cast. -/
def clean48 := Expr_castOp CastKind_uintCleanup (lit 48)
/-- Unsigned cast to 48 bits. -/
def uint48 := Expr_castOp CastKind_uintCast (lit 48)
/-- Expression pattern under two 48-bit cleanup casts. -/
def twice (e : Pattern Expr) := clean48 (clean48 e)
/-- Pattern of the local `name` read as a `uint48`. -/
def w48 (name : String) := clean48 (varP name)
/-- Pattern of the midpoint `low + (high - low + 1) / 2` with the generated casts. -/
def midpoint := twice (Expr_binary BinaryOp_add (w48 "low")
  (twice (Expr_binary BinaryOp_div
    (twice (Expr_binary BinaryOp_add (twice (Expr_binary BinaryOp_sub (w48 "high") (w48 "low"))) (uint48 (num 1))))
    (uint48 (num 2)))))
/-- Initializer of `middle` in the generated `_expired` loop, when the body has that shape. -/
def loopMidpoint : Option Expr := do
  let funDef ← model.core.table.lookup? key
  let .block [_,_,.block stmts] := funDef.body | none
  let some (.whileLoop _ (.block (.varDecl .uint256 "middle" (some expr) :: _))) := stmts[stmts.length-2]? | none
  return expr
theorem boundToSolidity : loopMidpoint = some midpoint.value :=
  (Option_some midpoint).sound _ (by native_decide)
end Inv08.Expiry
