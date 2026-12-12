import Inv32Normal
open SolidCore.Solidity.Source Inv32Division Inv32Scalar Inv32Actions Inv32QuoteExpr Inv32CeilFlags
namespace Inv32InverseSteps
theorem capRead (c : Context) (r : Runtime) (s : String) (v : Nat) (hv : v<R) (V : locals r s = some v) :
    (w s).run c.checked (locals r) = some v := Inv32ProductValues.cleanup (localWord s) _ _ _ hv V
end Inv32InverseSteps
