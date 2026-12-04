import Inv48Model
import RoundedMulDiv

open SolidCore.Solidity.Source Inv32Division Inv32Actions Inv32CeilFlags Inv32FloorFastPath
namespace Inv48.QuoteExecMath
open Inv48.Source Inv03
variable {table : FunctionTable}
variable (productLinked : Inv32Internal.ProductLinked table)
variable (floorLinked : Inv32FloorCall.FloorLinked table)
variable (roundsLinked : Inv32Library.LinkAt table Inv32Bodies.RoundsUp.key
  [.word "rounding"] [.flag "_ret0"] Inv32Bodies.RoundsUp.body)
variable (uintLinked : Inv32Library.LinkAt table Inv32Bodies.ToUint.key
  [.flag "b"] [.word "u"] Inv32Bodies.ToUint.body)
variable (roundedLinked : Inv32Library.LinkAt table Inv32Bodies.Ceil.key
  [.word "x",.word "y",.word "denominator",.word "rounding"] [.word "_ret0"] Inv32Bodies.Ceil.body)
set_option maxRecDepth 65536
set_option maxHeartbeats 20000000

/-- Mathematical result of `mulDiv` with the selected rounding direction. -/
abbrev rounded := RoundedMulDiv.rounded

theorem roundedCeil (x y d : Nat) (hp : 0<d) :
    rounded x y d true = ceilQuot (x*y) d :=
  RoundedMulDiv.roundedCeil x y d hp

theorem roundedFloor (x y d : Nat) : rounded x y d false = x*y/d :=
  RoundedMulDiv.roundedFloor x y d

include productLinked floorLinked roundsLinked uintLinked roundedLinked
theorem roundedCall (n : Nat) (c : Context) (r : Runtime) (a b den mode : String)
    (targets : List String) (x y d : Nat) (up : Bool) (hx : x<R) (hy : y<R) (hd : d<R)
    (hp : 0<d) (fits : rounded x y d up<R)
    (X : r.lookupLocal? a = some (.word x)) (Y : r.lookupLocal? b = some (.word y))
    (D : r.lookupLocal? den = some (.word d)) (U : r.lookupLocal? mode = some (.word (boolWord up))) :
    Stmt.eval (n+18) table c r
      (.internalCall targets Inv32Bodies.Ceil.key [.var a,.var b,.var den,.var mode]) =
      internalCallAssign r targets [.word (rounded x y d up)] :=
  RoundedMulDiv.roundedCall productLinked floorLinked roundsLinked uintLinked roundedLinked
    n c r a b den mode targets x y d up hx hy hd hp fits X Y D U

#print axioms roundedCall
end Inv48.QuoteExecMath
