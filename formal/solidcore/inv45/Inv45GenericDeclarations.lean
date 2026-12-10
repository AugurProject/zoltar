import Inv45AddReads
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.Add
theorem declareWord {c r e val} (n : Nat) (t : FunctionTable) (name : String) (H : Inv40.Reads c r (e : Pattern Source.Expr).value val) :
    Stmt.eval (n+1) t c r (fromVar name e).value=pure (.normal (r.declareLocal name (.word val))) := by
  have E : Expr.eval c r e.value=pure (.word val,r) := H _ (by omega)
  change Stmt.eval (n+1) t c r (.varDecl .uint256 name (some e.value))=_
  rw [Stmt.eval];dsimp only;rw [E];rfl
theorem declareSigned {c r e val} (n : Nat) (t : FunctionTable) (name : String) (H : Reads c r (e : Pattern Source.Expr).value (.int val)) :
    Stmt.eval (n+1) t c r (.varDecl .int256 name (some e.value))=pure (.normal (r.declareLocal name (.int val))) := by
  have E : Expr.eval c r e.value=pure (.int val,r) := H _ (by omega)
  rw [Stmt.eval];dsimp only;rw [E];rfl
theorem returnCast {c r e val} (n : Nat) (t : FunctionTable) (H : Reads c r (Shapes.signedCast (e : Pattern Source.Expr)).value (.int val)) :
    Stmt.eval (n+1) t c r (ret (Shapes.signedCast e)).value=pure (.returned r [.int val]) := by
  have E : Expr.evalReturnValue c r (Shapes.signedCast e).value=pure (.int val,r) := H _ (by omega)
  have list : Expr.evalReturnList c r [(Shapes.signedCast e).value]=pure ([.int val],r) := by
    change Expr.evalReturnListFuel (_+1+1) c r [(Shapes.signedCast e).value]=_
    simp only [Expr.evalReturnListFuel,E,Inv08.Authority.bindPure]
  change Stmt.eval (n+1) t c r (.returnValues [(Shapes.signedCast e).value])=_
  rw [Stmt.eval];dsimp only;rw [list];rfl
end Inv45.Add
