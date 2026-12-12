import Inv08Model
import Inv08ReleaseQuote
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies Inv32Division
namespace Inv08.ReleaseQuote
def values : Option (List Source.Expr) := do
  let f ← model.core.table.lookup? "__internal__preview(uint48)#[SolidCore.Solidity.Ty.uint 48]"
  let .block steps := f.body | none
  let some (.block body) := steps.getLast? | none
  let some (.returnValues vs) := body.getLast? | none
  return vs
def expected := seq [pending "ethIntegralNumerator" "lastEthIntegralNumerator",
  pending "repIntegralNumerator" "lastRepIntegralNumerator",Expr_castOp CastKind_uintCleanup (lit 48) (varP "expiredId")]
theorem checkedReturn : values = some expected.value := (Option_some expected).sound _ (by native_decide)

end Inv08.ReleaseQuote
