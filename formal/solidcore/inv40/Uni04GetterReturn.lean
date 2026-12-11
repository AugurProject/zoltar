import Uni04GetterCall
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Uni04

private theorem ib {α β : Type} (value : α) (next : α → SolI β) :
    EvmCompiler.Simulation.Interaction.bind (pure value) next=next value := rfl

theorem cast248Read (n : Nat) (c : Context) (r : Runtime) (e : Source.Expr) (value : Nat)
    (read : Source.Expr.evalFuel n c r e=pure (.word value,r)) :
    Source.Expr.evalFuel (n+1) c r (.castOp .uintCast 248 e)=pure (.word (value%2^248),r) := by
  rw [Source.Expr.evalFuel,read]
  simp only [Bind.bind,ib]
  change (do
    let v ← liftM (uintCast? 248 (.word value))
    pure (v,r) : SolI (Source.Value×Runtime))=_
  rw [cast248Word]
  rfl

def getterAnswer := cast 248 (cast 248 (u248 tmp))

theorem getterAnswerRead (c : Context) (r : Runtime) (value : Nat) (fit : value<2^248)
    (localValue : r.lookupLocal? tmp=some (.word value)) :
    Source.Expr.evalReturnValue c r getterAnswer.value=pure (.word value,r) := by
  have base := read248 c r tmp value fit localValue
  change Source.Expr.evalFuel 3 c r (.castOp .uintCleanup 248 (.var tmp))=_ at base
  have first := cast248Read 3 c r _ value base
  rw [Nat.mod_eq_of_lt fit] at first
  have second := cast248Read 4 c r _ value first
  rw [Nat.mod_eq_of_lt fit] at second
  exact second

end Uni04
