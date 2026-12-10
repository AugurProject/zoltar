import Inv45MainNumeric
import Inv45Model
import Inv03Bodies
import Inv32Hoist
import Inv32FloorStart

open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies Inv32Division
namespace Inv45.MainNumeric

private def twiceP (e : Pattern Expr) := Inv03.Bodies.clean (Inv03.Bodies.clean e)
private def operation (operator : Pattern BinaryOp) (a b : Pattern Expr) := twiceP (Expr_binary operator a b)
def productP := operation BinaryOp_mul
  (operation BinaryOp_mod (wvar "diffU") (wvar "numTicks")) (wvar "payout")
def offsetP := operation BinaryOp_add
  (operation BinaryOp_mul (operation BinaryOp_div (wvar "diffU") (wvar "numTicks")) (wvar "payout"))
  (operation BinaryOp_div (wvar "remainderProduct") (wvar "numTicks"))
def productStmt := Stmt_varDecl Ty_uint256 (lit "remainderProduct") (Option_some productP)
def offsetStmt := Stmt_varDecl Ty_uint256 (lit "scalarValueU") (Option_some offsetP)
private theorem productValue : productP.value=productExpr := rfl
private theorem offsetValue : offsetP.value=offsetExpr := rfl

abbrev key := "__internal___library_ScalarOutcomes_getScalarOutcomeName(uint256,string,uint256,int256,int256)#[SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.string,\n SolidCore.Solidity.Ty.uint 256,\n SolidCore.Solidity.Ty.int 256,\n SolidCore.Solidity.Ty.int 256]"
def fn? := model.core.table.lookup? key
theorem present : fn?.isSome := by native_decide
def fn := fn?.get present

def selectStep (index : Nat) : Stmt → Option Stmt
  | .block [_,_,_,_,_,_,.block steps] => steps[index]?
  | _ => none

theorem productSource : selectStep 2 fn.body=some productStmt.value :=
  (Option_some productStmt).sound _ (by native_decide)
theorem offsetSource : selectStep 3 fn.body=some offsetStmt.value :=
  (Option_some offsetStmt).sound _ (by native_decide)

private theorem lookupOther (r : Runtime) (name other : String) (v : Value) (different : other≠name) :
    (r.declareLocal name v).lookupLocal? other=r.lookupLocal? other := by
  cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h,Ne.symm different]
private theorem lookupHere (r : Runtime) (name : String) (v : Value) :
    (r.declareLocal name v).lookupLocal? name=some v := by
  cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h]

theorem generated_pair (fuel : Nat) (c : Context) (r : Runtime) (d n k : Nat)
    (word : d<R) (ticks : n<2^120) (positive : 0<n) (valid : k≤n)
    (D : r.lookupLocal? "diffU"=some (.word d))
    (N : r.lookupLocal? "numTicks"=some (.word n))
    (K : r.lookupLocal? "payout"=some (.word k)) :
    ∃ first second, selectStep 2 fn.body=some first ∧ selectStep 3 fn.body=some second ∧
      Stmt.evalList (fuel+1) model.core.table c r [first,second] = pure (.normal
        ((r.declareLocal "remainderProduct" (.word (product d n k))).declareLocal "scalarValueU" (.word (Scale.quotient d n k)))) := by
  let after := r.declareLocal "remainderProduct" (.word (product d n k))
  have P := productRead c r d n k word ticks positive valid D N K
  have O := offsetRead c after d n k word ticks positive valid
    ((lookupOther r _ _ _ (by decide)).trans D)
    ((lookupOther r _ _ _ (by decide)).trans N)
    ((lookupOther r _ _ _ (by decide)).trans K) (lookupHere r _ _)
  have first : Stmt.eval (fuel+1) model.core.table c r productStmt.value=pure (.normal after) :=
    Inv32Hoist.declEval fuel model.core.table c r "remainderProduct" .uint256 productExpr _ (P _ (by omega)) rfl
  have second : Stmt.eval (fuel+1) model.core.table c after offsetStmt.value=pure (.normal
      (after.declareLocal "scalarValueU" (.word (Scale.quotient d n k)))) :=
    Inv32Hoist.declEval fuel model.core.table c after "scalarValueU" .uint256 offsetExpr _ (O _ (by omega)) rfl
  refine ⟨productStmt.value,offsetStmt.value,productSource,offsetSource,?_⟩
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ first).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ second).trans
  rw [Stmt.evalList]

#print axioms generated_pair
end Inv45.MainNumeric
