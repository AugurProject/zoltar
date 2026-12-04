import Inv48RoundedTableCheck
import Inv48QuoteExecCore
open SolidCore.Solidity.Source Inv32Division
namespace Inv48.QuoteExec
private abbrev bindings := FeedBinding.generatedLinks
/-- `arithmetic` instantiated with the function-table links checked for the generated model. -/
theorem generatedArithmetic (n : Nat) (c : Context) (r : Runtime) (collateral price : Nat)
    (hc : collateral<R) (hp : price<R) (fits : repAmount collateral price<R)
    (A : r.lookupLocal? a0 = some (.word collateral))
    (B : r.lookupLocal? a1 = some (.word price))
    (D : r.lookupLocal? a2 = some (.word (10^18)))
    (U : r.lookupLocal? a3 = some (.word 1)) :
    Stmt.eval (n+18) Inv48.Source.model.core.table c r call =
      internalCallAssign r [tmp] [.word (repAmount collateral price)] :=
  arithmetic bindings.1 bindings.2.1 bindings.2.2.2.1 bindings.2.2.2.2 bindings.2.2.1
    n c r collateral price hc hp fits A B D U
/-- `capture` instantiated with the function-table links checked for the generated model. -/
theorem generatedCapture (n : Nat) (c : Context) (r next : Runtime) (collateral price : Nat)
    (hc : collateral<R) (hp : price<R) (fits : repAmount collateral price<R)
    (A : r.lookupLocal? a0 = some (.word collateral))
    (B : r.lookupLocal? a1 = some (.word price))
    (D : r.lookupLocal? a2 = some (.word (10^18)))
    (U : r.lookupLocal? a3 = some (.word 1))
    (write : r.assignLocal? tmp (.word (repAmount collateral price)) = some next) :
    Stmt.eval (n+19) Inv48.Source.model.core.table c r (.captureReturn [tmp] call) =
      pure (.normal next) :=
  capture bindings.1 bindings.2.1 bindings.2.2.2.1 bindings.2.2.2.2 bindings.2.2.1
    n c r next collateral price hc hp fits A B D U write
#print axioms generatedArithmetic
#print axioms generatedCapture
end Inv48.QuoteExec
