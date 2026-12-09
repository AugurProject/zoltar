import Inv32RatioStep
import Inv32ExactRatio
open SolidCore.Solidity.Source Inv32Division Inv32Actions Inv32Scalar Inv32Product Inv32QuoteExpr Inv32RatioTest
namespace Inv32RatioStep
def ss := match Inv32Bodies.Ratio.body with | .block [_,_,_,_,.block xs] => xs | _ => []
theorem loopLocation : ss[3]? = some (.whileLoop cond.core iteration) := by rfl
end Inv32RatioStep
