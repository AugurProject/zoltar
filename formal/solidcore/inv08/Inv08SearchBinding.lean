import Inv08Model
import Inv03Bodies
import Inv08Middle
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Expiry
def key := "__internal__expired(uint48)#[SolidCore.Solidity.Ty.uint 48]"
def loopMidpoint : Option Expr := do
  let funDef ← model.core.table.lookup? key
  let .block [_,_,.block stmts] := funDef.body | none
  let some (.whileLoop _ (.block (.varDecl .uint256 "middle" (some expr) :: _))) := stmts[stmts.length-2]? | none
  return expr
theorem boundToSolidity : loopMidpoint = some midpoint.value :=
  (Option_some midpoint).sound _ (by native_decide)
theorem evaluates (c : Context) (r : Runtime) (lo hi : Nat) (ch : c.checked=true)
    (pos : 0<lo) (ordered : lo<hi) (fit : hi<2^48)
    (L : locals r "low"=some lo) (H : locals r "high"=some hi) :
    ∃ term, loopMidpoint=some term ∧ term.eval c r=pure (.word (middle lo hi),r) := by
  refine ⟨formula.core,by rw [boundToSolidity,shape],evalFormula formula _ _ _ (by decide) ?_⟩
  rw [ch]
  exact computes _ _ _ pos ordered fit L H
end Inv08.Expiry
