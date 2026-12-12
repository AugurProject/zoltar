import Rep039TransferShape
import Rep039TransferCore
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32FloorStart Inv32FloorFastPath
namespace Rep039.Transfer
open Inv39
theorem returns (e : Source.Expr) (c : Context) (r : Runtime) (v : Nat) (t : FunctionTable) (n : Nat)
    (h : e.evalReturnValue c r = pure (.word v,r)) :
    Stmt.eval (n+1) t c r (.returnValues [e]) = pure (.returned r [.word v]) := by
  have vals : Expr.evalReturnList c r [e] = pure ([.word v],r) := by
    unfold Expr.evalReturnList
    change Expr.evalReturnListFuel (_+1) c r [e] = _
    rw [Expr.evalReturnListFuel]
    change (do let (v,s) ← e.evalReturnValue c r; let (vs,s') ← Expr.evalReturnListFuel _ c s []; pure (v::vs,s'))=_
    rw [h]; rfl
  rw [Stmt.eval]; dsimp only; rw [vals]; rfl
theorem goRun (n : Nat) (c : Context) (r : Runtime) (A : Nat → Prop) (b : Balances) (dst val : Nat)
    (X : r.lookupLocal? "owner"=some (.word c.sender)) (Y : r.lookupLocal? "to"=some (.word dst)) (Z : r.lookupLocal? "value"=some (.word val))
    (sv : c.sender<2^160) (dv : dst<2^160) (sn : c.sender≠0) (dn : dst≠0) (S : A c.sender) (D : A dst)
    (sep : SlotSeparation A) (book : Books A r.state b) (enough : val≤balance c.sender b) (fit : total b<R)
    (fields : c.storageFields=model.core.context.storageFields) (events : c.eventDecls=model.core.context.eventDecls) :
    ∃ next, Stmt.eval (n+15) model.core.table c r go.value=pure (.normal next) ∧ next.locals=r.locals ∧
      Books A next.state (move c.sender dst val b) ∧ next.state.loadSlot theoretical.slot=r.state.loadSlot theoretical.slot := by
  let t := model.core.table
  let one := r.pushScope.declareLocal "_ic_arg_0" (.word c.sender)
  let two := one.declareLocal "_ic_arg_1" (.word dst)
  let three := two.declareLocal "_ic_arg_2" (.word val)
  have vw := lt_of_le_of_lt (le_trans enough (balanceLE c.sender b)) fit
  have a := Inv32Hoist.declEval (n+13) t c r.pushScope "_ic_arg_0" .address (.var "owner") c.sender (Inv32Guards.readWord _ _ _ _ _ X) rfl
  have d := Inv32Hoist.declEval (n+13) t c one "_ic_arg_1" .address (.var "to") dst (Inv32Guards.readWord _ _ _ _ _ Y) rfl
  have v := Inv32Hoist.declEval (n+13) t c two "_ic_arg_2" .uint256 (Rep039.Mint.cv "value") val (Rep039.Mint.readClean _ _ _ _ _ vw Z) rfl
  obtain ⟨done,ev,locals,books,cap⟩ := transferCall n c three A b c.sender dst val "_ic_arg_0" "_ic_arg_1" "_ic_arg_2" rfl rfl rfl sv dv sn dn S D sep book enough fit fields events
  have call := Inv32Internal.capture _ t c three done [] _ ev
  refine ⟨done.popScope,?_,?_,books,cap⟩
  · apply Inv32Hoist.block
    exact (seqStep _ _ _ _ _ _ _ a).trans ((seqStep _ _ _ _ _ _ _ d).trans ((seqStep _ _ _ _ _ _ _ v).trans ((seqStep _ _ _ _ _ _ [] call).trans
      (show Stmt.evalList (n+14) t c done []=pure (.normal done) by rw [Stmt.evalList]))))
  · change done.locals.drop 1=r.locals
    rw [locals]; rfl
def start (r : Runtime) (dst val : Nat) := r.withFrame [("to",.word dst),("value",.word val),("_ret0",.word 0)]
theorem body (n : Nat) (c : Context) (r : Runtime) (A : Nat → Prop) (b : Balances) (dst val : Nat)
    (sv : c.sender<2^160) (dv : dst<2^160) (sn : c.sender≠0) (dn : dst≠0) (S : A c.sender) (D : A dst)
    (sep : SlotSeparation A) (book : Books A r.state b) (enough : val≤balance c.sender b) (fit : total b<R)
    (fields : c.storageFields=model.core.context.storageFields) (events : c.eventDecls=model.core.context.eventDecls) :
    ∃ next, Stmt.eval (n+17) model.core.table c (start r dst val) shape.value=pure (.returned next [.word 1]) ∧
      Books A next.state (move c.sender dst val b) ∧ next.state.loadSlot theoretical.slot=r.state.loadSlot theoretical.slot := by
  let t := model.core.table
  let outer := (start r dst val).pushScope
  let owned := outer.pushScope.declareLocal "owner" (.word c.sender)
  have vw := lt_of_le_of_lt (le_trans enough (balanceLE c.sender b)) fit
  have owner := Inv32Hoist.declEval (n+14) t c outer.pushScope "owner" .address .caller c.sender rfl rfl
  obtain ⟨out,moveEval,_,books,cap⟩ := goRun n c owned A b dst val rfl rfl rfl sv dv sn dn S D sep book enough fit fields events
  have ret := returns (.word 1) c out 1 t (n+14) rfl
  have inside := blockReturned (n+15) t c outer out _ _ ((seqStep _ _ _ _ _ _ _ owner).trans ((seqStep _ _ _ _ _ _ _ moveEval).trans (stop _ _ _ _ _ _ [] _ ret)))
  have skip : Stmt.eval (n+16) t c outer .skip=pure (.normal outer) := by rw [Stmt.eval]
  have param := cleanParamExec (n+15) t c outer "value" val vw rfl (by dsimp [outer,start]; write_param)
  refine ⟨out.popScope.popScope,?_,books,cap⟩
  apply blockReturned
  exact (seqStep _ _ _ _ _ _ _ skip).trans ((seqStep _ _ _ _ _ _ _ param).trans ((seqStep _ _ _ _ _ _ _ skip).trans (stop _ _ _ _ _ _ [] _ inside)))
end Rep039.Transfer
