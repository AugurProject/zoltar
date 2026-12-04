import Inv48PositiveTernaryCore
import Inv48PositiveTernaryLink
import Inv48FeedMathLinks
namespace Inv48.PositiveTernary
theorem execute :
    type_of% (Inv48.PositiveTernaryCore.execute Inv48.Source.model.core.table Inv48.FeedMath.uintLinked) :=
  Inv48.PositiveTernaryCore.execute Inv48.Source.model.core.table Inv48.FeedMath.uintLinked
theorem call :
    type_of% (Inv48.PositiveTernaryCore.call Inv48.Source.model.core.table linked Inv48.FeedMath.uintLinked) :=
  Inv48.PositiveTernaryCore.call Inv48.Source.model.core.table linked Inv48.FeedMath.uintLinked
end Inv48.PositiveTernary
