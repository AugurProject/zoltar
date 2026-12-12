import Inv08Model
import Inv08AuthorityShapes
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.Authority
theorem boundCode : (model.core.table.lookup? boundKey).map InternalFunction.body = some boundBody.value :=
  (Option_some boundBody).sound _ (by native_decide)
theorem ledgerCode : (model.core.table.lookup? ledgerKey).map InternalFunction.body = some ledgerBody.value :=
  (Option_some ledgerBody).sound _ (by native_decide)
end Inv08.Authority
