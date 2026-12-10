import Inv08Model
import Inv08MainCloneShapes
open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies
namespace Inv08.MainClone

theorem wordSource : (model.core.table.lookup? wordKey).map InternalFunction.body = some body.value :=
  (Option_some body).sound _ (by native_decide)

end Inv08.MainClone
