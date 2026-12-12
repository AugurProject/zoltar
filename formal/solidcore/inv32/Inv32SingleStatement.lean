import Inv32Normal
import Inv32FloorStart
open SolidCore.Solidity.Source Inv32Normal
namespace Inv32InverseCall
theorem single (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (s : Stmt) (out : Option Runtime)
    (h : Ends out (Stmt.eval n t c r s)) : Ends out (Stmt.evalList n t c r [s]) := by
  cases out with
  | none => exact reject _ _ _ _ _ [] h
  | some next => exact (Inv32FloorStart.seqStep _ _ _ _ _ _ [] h).trans (by rw [Stmt.evalList])
end Inv32InverseCall
