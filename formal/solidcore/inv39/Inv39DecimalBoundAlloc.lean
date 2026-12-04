import Inv45Allocation
import Inv45ByteStore
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv39.DecimalBoundAlloc
open Inv45 Inv45.Bytes
theorem newBytes (c : Context) (r : Runtime) (name : String) (size : Nat) (digit : r.lookupLocal? name=some (.word size))
    (small : size≤78) (cap : c.checkMemoryAllocation size=.ok size) :
    Expr.eval c r (Decimal.allocBytes name).value=pure (.bytes (List.replicate size 0),r) :=
  newBytesChecked c r name size digit small cap
theorem allocateBytes (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (dest lengthName : String) (size : Nat)
    (digits : r.lookupLocal? lengthName=some (.word size)) (small : size≤78) (cap : c.checkMemoryAllocation size=.ok size) :
    Stmt.eval (n+1) t c r (Decimal.mem dest (Option_some (Decimal.allocBytes lengthName))).value =
      pure (.normal ((allocate r (List.replicate size 0)).declareLocal dest (.memoryRef r.nextMemory))) :=
  allocateBytesChecked n t c r dest lengthName size digits small cap
theorem buffer (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (size : Nat)
    (digits : r.lookupLocal? "digits"=some (.word size)) (small : size≤78) (cap : c.checkMemoryAllocation size=.ok size) :
    Stmt.eval (n+1) t c r (Decimal.mem "buffer" (Option_some (Decimal.allocBytes "digits"))).value =
      pure (.normal ((allocate r (List.replicate size 0)).declareLocal "buffer" (.memoryRef r.nextMemory))) :=
  allocateBytesChecked n t c r "buffer" "digits" size digits small cap
end Inv39.DecimalBoundAlloc
