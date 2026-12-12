import Inv03Bodies

open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Expiry
def typed (name : String) (expr : Pattern Expr) := decl name (Option_some expr)
end Inv08.Expiry
