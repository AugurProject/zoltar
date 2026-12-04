import Inv48FeedMathLinks
import Inv48QuoteExecMath
namespace Inv48.FeedMath
/-- Rounded `x * y / d` from `QuoteExecMath`, rounding up when the flag is set. -/
abbrev rounded := QuoteExecMath.rounded
theorem roundedCeil (x y d : Nat) (hp : 0<d) :
    QuoteExecMath.rounded x y d true = Inv03.ceilQuot (x*y) d := QuoteExecMath.roundedCeil x y d hp
theorem roundedFloor (x y d : Nat) : QuoteExecMath.rounded x y d false = x*y/d := QuoteExecMath.roundedFloor x y d
/-- Execution of the rounded multiply-divide call, instantiated with this model's function links. -/
theorem roundedCall : type_of% (QuoteExecMath.roundedCall productLinked floorLinked roundsLinked uintLinked roundedLinked) :=
  QuoteExecMath.roundedCall productLinked floorLinked roundsLinked uintLinked roundedLinked
#print axioms roundedCall
end Inv48.FeedMath
