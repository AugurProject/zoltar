import SolidCore.Solidity.Checked
open SolidCore.Solidity.Source
namespace CarrierEdge
theorem output (fuel : Nat) (table : FunctionTable) (c : Context) (r : Runtime)
    (data : Expr) (value : Value) (next : Runtime) (bytes : List Byte)
    (constructing : c.construction = true)
    (read : (Expr.eval c r data).caught = pure (.ok (value, next)))
    (resolved : next.derefMemoryValueDeep value = .ok (.bytes bytes)) :
    Stmt.eval (fuel + 1) table c r (.returnPrefixedCode data) =
      pure (Result.constructorReturned next (0 :: bytes)) := by
  simp only [Stmt.eval, constructing, read]
  change (show SolI Result from match next.derefMemoryValueDeep value with
    | .ok (.bytes bs) => pure (Result.constructorReturned next (0 :: bs))
    | _ => pure (Result.reverted next RevertData.typeMismatch)) = _
  rw [resolved]
theorem collected (fn : FunctionDef) (initial : State) (r : Runtime) (bytes : List Byte) :
    fn.callBodyResult initial (.constructorReturned r (0 :: bytes)) =
      .returned { r.state with constructorOutput? := some (0 :: bytes), rawReturnData? := none } [] := rfl
#print axioms output
#print axioms collected
end CarrierEdge
