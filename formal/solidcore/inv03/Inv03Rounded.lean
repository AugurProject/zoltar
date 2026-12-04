import Inv03SettlementMath
import RoundedMulDiv

open SolidCore.Solidity.Source Inv32Division Inv32Actions
namespace Inv03

/-- Value returned by the checked `Math.mulDiv`, rounded up when `up` holds. -/
abbrev rounded := RoundedMulDiv.rounded
theorem roundedCeil (x y d : Nat) (hp : 0<d) :
    rounded x y d true = ceilQuot (x*y) d :=
  RoundedMulDiv.roundedCeil x y d hp

theorem roundedFloor (x y d : Nat) : rounded x y d false = x*y/d :=
  RoundedMulDiv.roundedFloor x y d

theorem roundedCall (n : Nat) (c : Context) (r : Runtime) (a b den mode : String)
    (targets : List String) (x y d : Nat) (up : Bool) (hx : x<R) (hy : y<R) (hd : d<R)
    (hp : 0<d) (fits : rounded x y d up<R)
    (X : r.lookupLocal? a = some (.word x)) (Y : r.lookupLocal? b = some (.word y))
    (D : r.lookupLocal? den = some (.word d)) (U : r.lookupLocal? mode = some (.word (boolWord up))) :
    Stmt.eval (n+18) model.core.table c r
      (.internalCall targets Inv32Bodies.Ceil.key [.var a,.var b,.var den,.var mode]) =
      internalCallAssign r targets [.word (rounded x y d up)] :=
  RoundedMulDiv.roundedCall productLinked floorLinked roundsLinked uintLinked roundedLinked
    n c r a b den mode targets x y d up hx hy hd hp fits X Y D U
end Inv03
