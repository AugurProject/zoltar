import Inv45MainSigned
import Inv45MainNumericBindings
import Inv32Assign
import Inv32Blocks

open SolidCore.Solidity.Source Inv32Shapes Inv03.Bodies Inv32Division
namespace Inv45.MainNumeric

private def unsignedP (name : String) := Inv03.Bodies.clean (Expr_castOp CastKind_uintCast (lit 256) (varP name))
private def twiceP (e : Pattern Expr) := Inv03.Bodies.clean (Inv03.Bodies.clean e)
private def differenceP := twiceP (Expr_binary BinaryOp_sub (unsignedP "maxValue") (unsignedP "minValue"))
private def sumP := Shapes.signedCast (Shapes.signedCast (twiceP (Expr_binary BinaryOp_add
  (unsignedP "minValue") (wvar "scalarValueU"))))
private def intTy : Pattern Ty where
  value := .int256
  test | .int256 => true | _ => false
  sound s h := by split at h <;> simp_all

def prefixSteps := [decl "diffU" Option_none,
  Stmt_unchecked (block [assign "diffU" differenceP]), productStmt,offsetStmt,
  Stmt_varDecl intTy (lit "scalarValue") Option_none,
  Stmt_unchecked (block [assign "scalarValue" sumP])]

def prefixP := seq prefixSteps

def selectPrefix : Stmt → Option (List Stmt)
  | .block [_,_,_,_,_,_,.block steps] => some (steps.take 6)
  | _ => none

theorem prefixSource : selectPrefix fn.body=some prefixP.value :=
  (Option_some prefixP).sound _ (by native_decide)

def numericResult (r : Runtime) (lo hi : Int) (n k : Nat) :=
  let d := (hi-lo).toNat
  let q := Scale.quotient d n k
  (((r.declareLocal "diffU" (.word d)).declareLocal "remainderProduct" (.word (product d n k))).declareLocal
    "scalarValueU" (.word q)).declareLocal "scalarValue" (.int (Signed.word (lo+↑q)))

private theorem lookupOther (r : Runtime) (name other : String) (v : Value) (different : other≠name) :
    (r.declareLocal name v).lookupLocal? other=r.lookupLocal? other := by
  cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h,Ne.symm different]
private theorem lookupHere (r : Runtime) (name : String) (v : Value) :
    (r.declareLocal name v).lookupLocal? name=some v := by
  cases h : r.locals <;> simp [Runtime.declareLocal,Runtime.lookupLocal?,LocalEnv.declare,LocalEnv.lookup?,Frame.lookup?,h]
private theorem pushLookup (r : Runtime) (name : String) : r.pushScope.lookupLocal? name=r.lookupLocal? name := by
  simp [Runtime.lookupLocal?,Runtime.pushScope,LocalEnv.lookup?,Frame.lookup?]

private theorem setDifference (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (lo hi : Int)
    (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (high : r.lookupLocal? "maxValue"=some (.int (Signed.word hi))) :
    Stmt.eval (fuel+3) t c (r.declareLocal "diffU" (.word 0))
      (.unchecked (.block [.assign (.var "diffU") differenceExpr]))=
        pure (.normal (r.declareLocal "diffU" (.word (hi-lo).toNat))) := by
  let start := r.declareLocal "diffU" (.word 0)
  let final := r.declareLocal "diffU" (.word (hi-lo).toNat)
  let context := {c with checked:=false}
  have low' := (pushLookup start _).trans ((lookupOther r _ _ _ (by decide)).trans low)
  have high' := (pushLookup start _).trans ((lookupOther r _ _ _ (by decide)).trans high)
  have read := differenceRead c start.pushScope lo hi L H rise low' high'
  have store : start.pushScope.assignLocal? "diffU" (.word (hi-lo).toNat)=some final.pushScope := by
    cases h : r.locals <;> simp [start,final,Runtime.assignLocal?,Runtime.declareLocal,Runtime.pushScope,Runtime.lookupLocal?,
      LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?,h]
  have run := Inv32Assign.scalarCast fuel t context start.pushScope final.pushScope "diffU" 0 (hi-lo).toNat
    .uintCleanup 256 (clean (.binary .sub (unsigned "maxValue") (unsigned "minValue")))
    ((pushLookup start _).trans (lookupHere r _ _)) (read _ (by decide)) store
  change Stmt.eval _ _ _ _ (.unchecked (.block [_]))=_
  rw [Stmt.eval]
  exact Inv32Blocks.one _ _ _ start final.pushScope _ run

private theorem assignInt (fuel : Nat) (t : FunctionTable) (c : Context) (r final : Runtime)
    (name : String) (old value : Nat) (expr : Expr)
    (located : r.lookupLocal? name=some (.int old))
    (read : Expr.eval c r (.castOp .intCleanup 256 expr)=pure (.int value,r))
    (store : r.assignLocal? name (.int value)=some final) :
    Stmt.eval (fuel+1) t c r (.assign (.var name) (.castOp .intCleanup 256 expr))=pure (.normal final) := by
  have noStorage : r.lookupStorageBase? name=none := by simp [Runtime.lookupStorageBase?,located]
  have notMem : (LValue.var name).wantsMemoryRefRhs r=false := by
    simp [LValue.wantsMemoryRefRhs,Runtime.lookupMemoryRef?,located]
  have resolve : (LValue.var name).resolveWithRuntime c r=pure (.local name,r) := by
    change Expr.resolveLValueFuel ((Expr.var name).orderFuel+1) c r (.var name)=_
    rw [Expr.resolveLValueFuel,noStorage,located]
  rw [Stmt.eval]
  dsimp only
  rw [notMem]
  simp only [Bool.false_eq_true,ite_false,read]
  change (do match ← ((LValue.var name).resolveWithRuntime c r).caught with
    | .ok (target,z) => match target.write c z (.int value) with
      | .ok updated => pure (Result.normal updated)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err))=_
  rw [resolve]
  have written : (ResolvedLValue.local name).write c r (.int value)=.ok final := by
    simp [ResolvedLValue.write,store]
  change (match (ResolvedLValue.local name).write c r (.int value) with
    | .ok updated => (pure (.normal updated) : SolI Result)
    | .error err => pure (.reverted r err))=_
  rw [written]

private theorem setSum (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (lo : Int) (q : Nat)
    (L : Signed.inRange lo) (Q : q<R) (range : Signed.inRange (lo+↑q))
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (value : r.lookupLocal? "scalarValueU"=some (.word q)) :
    Stmt.eval (fuel+3) t c (r.declareLocal "scalarValue" (.int 0))
      (.unchecked (.block [.assign (.var "scalarValue") sumExpr]))=
        pure (.normal (r.declareLocal "scalarValue" (.int (Signed.word (lo+↑q))))) := by
  let start := r.declareLocal "scalarValue" (.int 0)
  let final := r.declareLocal "scalarValue" (.int (Signed.word (lo+↑q)))
  let context := {c with checked:=false}
  have read := sumRead c start.pushScope lo q L Q range
    ((pushLookup start _).trans ((lookupOther r _ _ _ (by decide)).trans low))
    ((pushLookup start _).trans ((lookupOther r _ _ _ (by decide)).trans value))
  have store : start.pushScope.assignLocal? "scalarValue" (.int (Signed.word (lo+↑q)))=some final.pushScope := by
    cases h : r.locals <;> simp [start,final,Runtime.assignLocal?,Runtime.declareLocal,Runtime.pushScope,Runtime.lookupLocal?,
      LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?,h]
  have run := assignInt fuel t context start.pushScope final.pushScope "scalarValue" 0 _ (.castOp .intCleanup 256 (op .add (unsigned "minValue") (wordVar "scalarValueU")))
    ((pushLookup start _).trans (lookupHere r _ _)) (read _ (by decide)) store
  change Stmt.eval _ _ _ _ (.unchecked (.block [_]))=_
  rw [Stmt.eval]
  exact Inv32Blocks.one _ _ _ start final.pushScope _ run

theorem prefixRun (fuel : Nat) (t : FunctionTable) (c : Context) (r : Runtime) (lo hi : Int) (n k : Nat)
    (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (ticks : n<2^120) (positive : 0<n) (valid : k≤n)
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (high : r.lookupLocal? "maxValue"=some (.int (Signed.word hi)))
    (N : r.lookupLocal? "numTicks"=some (.word n))
    (K : r.lookupLocal? "payout"=some (.word k)) :
    Stmt.evalList (fuel+3) t c r prefixP.value=pure (.normal (numericResult r lo hi n k)) := by
  let d := (hi-lo).toNat
  let q := Scale.quotient d n k
  let a := r.declareLocal "diffU" (.word 0)
  let b := r.declareLocal "diffU" (.word d)
  let z := b.declareLocal "remainderProduct" (.word (product d n k))
  let v := z.declareLocal "scalarValueU" (.word q)
  let e := v.declareLocal "scalarValue" (.int 0)
  have distance := Scale.distance lo hi L H rise
  have range := Scale.bounds lo hi n k L H rise positive valid
  have word : d<R := distance.2.1
  have bN : b.lookupLocal? "numTicks"=some (.word n) := (lookupOther r _ _ _ (by decide)).trans N
  have bK : b.lookupLocal? "payout"=some (.word k) := (lookupOther r _ _ _ (by decide)).trans K
  have bD : b.lookupLocal? "diffU"=some (.word d) := lookupHere r _ _
  have P := productRead c b d n k word ticks positive valid bD bN bK
  have O := offsetRead c z d n k word ticks positive valid
    ((lookupOther b _ _ _ (by decide)).trans bD)
    ((lookupOther b _ _ _ (by decide)).trans bN)
    ((lookupOther b _ _ _ (by decide)).trans bK) (lookupHere b _ _)
  have vLow : v.lookupLocal? "minValue"=some (.int (Signed.word lo)) :=
    (lookupOther z _ _ _ (by decide)).trans ((lookupOther b _ _ _ (by decide)).trans
      ((lookupOther r _ _ _ (by decide)).trans low))
  have first : Stmt.eval (fuel+3) t c r (.varDecl .uint256 "diffU" none)=pure (.normal a) := by
    rw [Stmt.eval];dsimp only;rw [Ty.defaultValue]
  have second := setDifference fuel t c r lo hi L H rise low high
  have third : Stmt.eval (fuel+3) t c b productStmt.value=pure (.normal z) :=
    Inv32Hoist.declEval (fuel+2) t c b "remainderProduct" .uint256 productExpr _ (P _ (by omega)) rfl
  have fourth : Stmt.eval (fuel+3) t c z offsetStmt.value=pure (.normal v) :=
    Inv32Hoist.declEval (fuel+2) t c z "scalarValueU" .uint256 offsetExpr _ (O _ (by omega)) rfl
  have fifth : Stmt.eval (fuel+3) t c v (.varDecl .int256 "scalarValue" none)=pure (.normal e) := by
    rw [Stmt.eval];dsimp only;rw [Ty.defaultValue]
  have sixth := setSum fuel t c v lo q L range.1 range.2 vLow (lookupHere z _ _)
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ first).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ second).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ third).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ fourth).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ fifth).trans
  apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ sixth).trans
  change Stmt.evalList (fuel+3) t c (numericResult r lo hi n k) [] = _
  rw [Stmt.evalList.eq_def]

theorem generated_prefix (fuel : Nat) (c : Context) (r : Runtime) (lo hi : Int) (n k : Nat)
    (L : Signed.inRange lo) (H : Signed.inRange hi) (rise : lo<hi)
    (ticks : n<2^120) (positive : 0<n) (valid : k≤n)
    (low : r.lookupLocal? "minValue"=some (.int (Signed.word lo)))
    (high : r.lookupLocal? "maxValue"=some (.int (Signed.word hi)))
    (N : r.lookupLocal? "numTicks"=some (.word n))
    (K : r.lookupLocal? "payout"=some (.word k)) :
    ∃ actual, selectPrefix fn.body=some actual ∧
      Stmt.evalList (fuel+3) model.core.table c r actual=pure (.normal (numericResult r lo hi n k)) :=
  ⟨prefixP.value,prefixSource,prefixRun fuel model.core.table c r lo hi n k L H rise ticks positive valid low high N K⟩

#print axioms generated_prefix
end Inv45.MainNumeric
