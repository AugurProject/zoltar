import Inv48PositiveMaxCore
import Inv48PositiveMaxShape
import Inv48PositiveTernary
namespace Inv48.PositiveMax
theorem execute : type_of% (Inv48.PositiveMaxCore.execute Inv48.Source.model.core.table Inv48.PositiveTernary.linked Inv48.FeedMath.uintLinked) :=
  Inv48.PositiveMaxCore.execute Inv48.Source.model.core.table Inv48.PositiveTernary.linked Inv48.FeedMath.uintLinked
theorem call : type_of% (Inv48.PositiveMaxCore.call Inv48.Source.model.core.table linked Inv48.PositiveTernary.linked Inv48.FeedMath.uintLinked) :=
  Inv48.PositiveMaxCore.call Inv48.Source.model.core.table linked Inv48.PositiveTernary.linked Inv48.FeedMath.uintLinked
end Inv48.PositiveMax
