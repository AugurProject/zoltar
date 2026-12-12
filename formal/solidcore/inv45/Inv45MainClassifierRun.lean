import Inv45MainClassifierReads
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.MainClassifier
theorem assignBinary (fuel : Nat) (t : FunctionTable) (c : Context) (r next : Runtime)
    (name : String) (old v : Nat) (op : Source.BinaryOp) (lhs rhsExpr : Source.Expr)
    (bound : r.lookupLocal? name = some (.word old))
    (rhs : Expr.eval c r (.binary op lhs rhsExpr) = pure (.word v,r))
    (store : r.assignLocal? name (.word v) = some next) :
    Stmt.eval (fuel+1) t c r (.assign (.var name) (.binary op lhs rhsExpr)) = pure (.normal next) := by
  have notMem : (LValue.var name).wantsMemoryRefRhs r = false := by
    simp [LValue.wantsMemoryRefRhs, Runtime.lookupMemoryRef?, bound]
  rw [Stmt.eval]
  dsimp only
  rw [notMem]
  simp only [Bool.false_eq_true, ite_false, rhs]
  change (do
    match ← ((LValue.var name).resolveWithRuntime c r).caught with
    | .ok (target,r') => match target.write c r' (.word v) with
      | .ok updated => pure (Result.normal updated)
      | .error err => pure (Result.reverted r err)
    | .error err => pure (Result.reverted r err)) = _
  rw [Inv32Writes.resolve c r name old bound]
  have stored : (ResolvedLValue.local name).write c r (.word v) = .ok next := by simp [ResolvedLValue.write,store]
  change (match (ResolvedLValue.local name).write c r (.word v) with
    | .ok updated => (pure (Result.normal updated) : SolI Result)
    | .error err => pure (Result.reverted r err)) = _
  rw [stored]

def entry (r : Runtime) (q answer second : Nat) := r.withFrame [
  ("questionId",.word q),("answer",.word answer),("malformed",.word 0),("invalid",.word 0),("secondPart",.word second)]

theorem execution (fuel : Nat) (c : Context) (r : Runtime) (q n k : Nat)
    (Q : q<R) (N : n<Answer.radix) (pos : 0<n) (valid : k≤n)
    (fields : c.storageFields=model.core.storageFields)
    (stored : wordBitRange 96 120 (r.state.loadSlot (Public.questionMemberSlot q 2))=n) :
    Stmt.eval (fuel+5) model.core.table c (entry r q (Answer.encode n k) 0) fn.body=
      pure (.normal (entry r q (Answer.encode n k) k)) := by
  let t := model.core.table
  let start := entry r q (Answer.encode n k) 0
  let done := entry r q (Answer.encode n k) k
  let s := start.pushScope.pushScope
  let a := s.declareLocal "firstPart" (.word (n-k))
  let b := done.pushScope.pushScope.declareLocal "firstPart" (.word (n-k))
  let v := b.declareLocal "numTicks" (.word n)
  have W : n<R := lt_trans N (by decide)
  have cleanQ := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "questionId" q Q rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have cleanA := Inv32FloorFastPath.cleanParamExec (fuel+3) t c start.pushScope "answer" _ (Answer.fit n k N valid) rfl
    (by simp [start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have reserved : Stmt.eval (fuel+3) t c s (Stmt_ifElse reservedExpr (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip).value=pure (.normal s) := by
    have no := MulDiv.branchFalse (fuel+2) t c s (Stmt_returnValues (seq [num 1,num 0,num 0])) Stmt_skip _
      (reservedRead c s n k N valid rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have invalidRun : Stmt.eval (fuel+3) t c s (assign "invalid" flag).value=pure (.normal s) :=
    assignBinary _ _ _ _ _ "invalid" 0 0 .eq (clean (shr (varP "answer") (num 255))).value (num 0).value rfl
      (flagRead c s n k N valid rfl _ (Nat.le_succ _))
      (by simp [s,start,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have firstRun : Stmt.eval (fuel+3) t c s (decl "firstPart" (Option_some firstP)).value=pure (.normal a) :=
    Inv32Hoist.declEval _ t c s "firstPart" .uint256 firstP.value (n-k)
      (firstRead c s n k N valid rfl _ (Nat.le_succ _)) rfl
  have secondRun : Stmt.eval (fuel+3) t c a (assign "secondPart" secondP).value=pure (.normal b) :=
    Inv32Assign.scalarCast _ _ _ _ _ "secondPart" 0 k .uintCast 120 _ rfl
      (secondRead c a n k N valid rfl _ (Nat.le_succ _))
      (by simp [a,b,s,start,done,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have invalidSkip : Stmt.eval (fuel+3) t c b (Stmt_ifElse (varP "invalid") invalidReturn Stmt_skip).value=pure (.normal b) := by
    have no := MulDiv.branchFalse (fuel+2) t c b invalidReturn Stmt_skip (varP "invalid") (Inv08.localReads c b "invalid" 0 rfl)
    exact no.trans (by change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval])
  have ticksRun : Stmt.eval (fuel+3) t c b (decl "numTicks" (Option_some ticksP)).value=pure (.normal v) :=
    Inv32Hoist.declEval _ t c b "numTicks" .uint256 ticksP.value n
      (ticksRead c b q n W fields rfl stored) rfl
  have malformedRun : Stmt.eval (fuel+3) t c v (assign "malformed" malformedP).value=pure (.normal v) := by
    apply assignBinary _ _ _ _ _ "malformed" 0 0 .boolOr
      (Expr_binary BinaryOp_eq (wvar "numTicks") (num 0)).value
      (.binary .ne sumP.value (wvar "numTicks").value) rfl
      (malformedRead c v n k W pos valid rfl rfl rfl _ (Nat.le_succ _))
    simp [v,b,done,entry,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
      Runtime.declareLocal,LocalEnv.declare,LocalEnv.assign?,LocalEnv.lookup?,Frame.lookup?,Frame.assign?,Value.coerceLike?]
  have run : Stmt.evalList (fuel+3) t c s (steps.map Pattern.value)=pure (.normal v) := by
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ reserved).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ invalidRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ firstRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ secondRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ invalidSkip).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ ticksRun).trans
    apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ malformedRun).trans
    change Stmt.evalList (fuel+3) t c v []=_
    rw [Stmt.evalList.eq_def]
  have inner : Stmt.eval (fuel+4) t c start.pushScope (block steps).value=pure (.normal done.pushScope) := by
    rw [show (block steps).value=Source.Stmt.block (steps.map Pattern.value) from rfl,Stmt.eval]
    dsimp only
    rw [run]
    rfl
  have skip : Stmt.eval (fuel+4) t c start.pushScope Stmt_skip.value=pure (.normal start.pushScope) := by
    change Stmt.eval _ _ _ _ .skip=_;rw [Stmt.eval]
  have cq : Stmt.eval (fuel+4) t c start.pushScope (param "questionId").value=pure (.normal start.pushScope) := cleanQ
  have ca : Stmt.eval (fuel+4) t c start.pushScope (param "answer").value=pure (.normal start.pushScope) := cleanA
  rw [source]
  change Stmt.eval _ _ _ _ (.block [_,_,_,_,_,_])=_
  rw [Stmt.eval];dsimp only
  rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ cq,Inv32FloorStart.seqStep _ _ _ _ _ _ _ ca,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,
    Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip,Inv32FloorStart.seqStep _ _ _ _ _ _ _ inner,Stmt.evalList]
  rfl

#print axioms execution
end Inv45.MainClassifier
