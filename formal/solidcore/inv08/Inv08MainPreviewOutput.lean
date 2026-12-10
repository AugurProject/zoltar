import Inv08MainPreviewAmount
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies Inv32Shapes
namespace Inv08.MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

private theorem returnPair (n : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (x y : String) (a b : Nat)
    (X : r.lookupLocal? x=some (.word a)) (Y : r.lookupLocal? y=some (.word b)) :
    Stmt.eval (n+1) t c r (.returnValues [.var x,.var y])=pure (.returned r [.word a,.word b]) := by
  have read (name : String) (v : Nat) (h : r.lookupLocal? name=some (.word v)) :
      Expr.evalReturnValue c r (.var name)=pure (.word v,r) := by
    simp only [Expr.evalReturnValue,Runtime.lookupMemoryRef?,h]
    exact Inv32Guards.readWord _ _ _ _ _ h
  have list : Expr.evalReturnList c r [.var x,.var y]=pure ([.word a,.word b],r) := by
    change Expr.evalReturnListFuel (_+1+1+1) c r _=_
    simp only [Expr.evalReturnListFuel,read x a X,read y b Y,pb]
  rw [Stmt.eval]
  dsimp only
  rw [list]
  rfl

def outputEnd (base : Nat) (r : Runtime) (tm id paid v : Nat) :=
  (outputFrame base r tm id paid).pushScope.declareLocal out1 (.word v)

set_option maxHeartbeats 800000 in
theorem outputExec (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (h : Ready r.state base tm) :
    let id := q r.state base tm
    let paid := payout r.state base tm
    output.value.eval (n+9) model.core.table c (temp base r tm id id)=
      pure (.returned (temp base r tm id id) [.word paid,.word id]) := by
  let t := model.core.table
  let id := q r.state base tm
  let paid := payout r.state base tm
  let src := temp base r tm id id
  let final := outputEnd base r tm id paid id
  have Z0 := Inv32FloorStart.zero (n+7) t c src.pushScope out0
  have A := amountExec n c r base tm h
  have Z1 := Inv32FloorStart.zero (n+6) t c (outputFrame base r tm id paid).pushScope out1
  have S := Inv32Assign.scalarCast (n+6) t c (outputEnd base r tm id paid 0) final out1 0 id _ _ _ rfl
    (MainExpiry.local48 c _ "expiredId" id h.qFit rfl _ (Nat.le_succ _))
    (by dsimp [final,outputEnd,out1];amount_write)
  have R' := returnPair (n+6) t c final out0 out1 paid id rfl rfl
  have tail : (block [decl out1 Option_none,assign out1 (Expiry.w48 "expiredId"),
      Stmt_returnValues (seq [varP out0,varP out1])]).value.eval (n+8) t c (outputFrame base r tm id paid)=
      pure (.returned (outputFrame base r tm id paid) [.word paid,.word id]) :=
    Inv32FloorFastPath.blockReturned _ _ _ _ final _ _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z1).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ R')))
  exact Inv32FloorFastPath.blockReturned _ _ _ _ (outputFrame base r tm id paid) _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z0).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ tail)))

#print axioms outputExec
end Inv08.MainPreview
