import Rep039MintEffects
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Rep039.Mint

def enter (r : Runtime) (addr val : Nat) := r.withFrame [("account",.word addr),("valueAttoRep",.word val)]
theorem wrapAuthorized (fuel : Nat) (c : Context) (r : Runtime) (addr val : Nat)
    (fit : val<R) (senderFit : c.sender<R) (fields : c.immutableFields=model.core.context.immutableFields)
    (authorized : r.state.immutable? "zoltar"=some (.word c.sender)) (next : Runtime)
    (body : Stmt.eval (fuel+1) model.core.table c (enter r addr val).pushScope.pushScope.pushScope effects.value=pure (.normal next)) :
    Stmt.eval (fuel+5) model.core.table c (enter r addr val) shape.value=pure (.normal next.popScope.popScope.popScope) := by
  let t := model.core.table
  let start := enter r addr val
  let outer := start.pushScope
  let middle := outer.pushScope
  let inner := middle.pushScope
  have guard := Inv39.authorized c t inner (fuel+1) fields senderFit authorized
  have call := Inv32Internal.capture (fuel+1) t c inner next [] _ body
  have modBlock := Inv32Hoist.block (fuel+2) t c middle next _ ((seqStep _ _ _ _ _ _ _ guard).trans
    ((seqStep _ _ _ _ _ _ [] call).trans (show Stmt.evalList (fuel+2) t c next []=pure (.normal next) by rw [Stmt.evalList])))
  have group := Inv32Blocks.one _ _ _ _ _ _ modBlock
  have skip : Stmt.eval (fuel+4) t c outer .skip=pure (.normal outer) := by rw [Stmt.eval]
  have param := cleanParamExec (fuel+3) t c outer "valueAttoRep" val fit rfl (by dsimp [outer,start,enter];write_param)
  apply Inv32Hoist.block
  exact (seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ param).trans ((seqStep _ _ _ _ _ _ [] group).trans
    (show Stmt.evalList (fuel+4) t c next.popScope.popScope []=pure (.normal next.popScope.popScope) by rw [Stmt.evalList])))

#print axioms wrapAuthorized
end Rep039.Mint
