import Inv48QuoteBound
import Inv48QuoteMemoryFunding
open SolidCore.Solidity.Source Inv32Division Inv32CeilFlags
namespace Inv48.QuoteMemory
private abbrev links := FeedBinding.generatedLinks
/-- `fundedQuote` instantiated with the function-table links checked for the generated model. -/
theorem generatedFundedQuote (n : Nat) (c : Context) (r : Runtime)
    (id oldA oldB h e s collateral price : Nat)
    (ref : r.lookupLocal? "quote" = some (.memoryRef id))
    (mem : r.loadMemory? id = some (tuple oldA oldB h e s))
    (C : r.lookupLocal? "requestedInitialAttoWeth" = some (.word collateral))
    (P : r.lookupLocal? "proposedRepPerEthPrice" = some (.word price))
    (hc : collateral<R) (hp : price<R) (fits : Inv48.QuoteExec.repAmount collateral price<R) :
    let r0 := put r id collateral oldB h e s
    Stmt.evalList (n+20) Inv48.Source.model.core.table c r
      (.assign (.index (.var "quote") (.word 0))
        (.castOp .uintCleanup 256 (.var "requestedInitialAttoWeth")) :: fundingCode) =
      pure (.normal (put (Inv32OneArg.store r0 h0 (Inv48.QuoteExec.repAmount collateral price))
        id collateral (Inv48.QuoteExec.repAmount collateral price) h e s)) :=
  fundedQuote links.1 links.2.1 links.2.2.2.1 links.2.2.2.2 links.2.2.1
    n c r id oldA oldB h e s collateral price ref mem C P hc hp fits
#print axioms generatedFundedQuote
end Inv48.QuoteMemory
