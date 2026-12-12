import Qst01CategoricalStorage
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Inv45.CategoricalName
open Public Bytes MainPublic

def namedBytes (count answer : Nat) (bs : List Nat) :=
  if answer=0 then GetterEarly.invalidBytes else if count<answer then GetterEarly.malformedBytes else bs
abbrev zeroExpr : Source.Expr := .binary .eq (wvar "answer").value (.word 0)
abbrev overExpr : Source.Expr := .binary .gt (wvar "answer").value (wvar "labelCount").value
abbrev invalidStmt : Source.Stmt := .returnValues [.byteArray GetterEarly.invalidBytes]
abbrev malformedStmt : Source.Stmt := .returnValues [.byteArray GetterEarly.malformedBytes]
abbrev labelStmt : Source.Stmt := .returnValues [labelExpr.value]
def branchSteps : List Source.Stmt := [.ifElse zeroExpr invalidStmt .skip,.ifElse overExpr malformedStmt labelStmt]

theorem branchExecution (fuel : Nat) (c : Context) (r : Runtime) (q answer count : Nat) (bs : List Nat)
    (A : answer<R) (C : count<R) (fields : c.storageFields=model.core.storageFields)
    (stored : r.state.loadSlot (labelsSlot q)=count)
    (qLook : r.lookupLocal? "questionId"=some (.word q))
    (aLook : r.lookupLocal? "answer"=some (.word answer))
    (countLook : r.lookupLocal? "labelCount"=some (.word count))
    (bytes : 0<answer → answer≤count → r.state.loadStorageBytesAt (labelSlot q (answer-1))=.ok bs) :
    Stmt.eval (fuel+3) model.core.table c r MainPublic.categorical.value=
      pure (.returned r [.bytes (namedBytes count answer bs)]) := by
  let t := model.core.table
  let b := r.pushScope
  have answerWord := MulDiv.wordVar c b "answer" answer A (by simpa only [b,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?] using aLook)
  have countWord := MulDiv.wordVar c b "labelCount" count C (by simpa only [b,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?] using countLook)
  have eqRead := Inv08.ReleaseQuote.binary answerWord (Inv08.Authority.literal c b 0 (by decide)) .eq
    (by intro h;cases h) (by intro h;cases h) (Inv32WideGuards.eqWord c.checked answer 0 A (by decide))
  have gtRead := Inv08.ReleaseQuote.binary answerWord countWord .gt
    (by intro h;cases h) (by intro h;cases h)
    (by cases c.checked <;> exact Inv32WideGuards.gtWord answer count A C)
  have retInvalid : Stmt.eval (fuel+1) t c b invalidStmt=
      pure (.returned b [.bytes GetterEarly.invalidBytes]) := by
    rw [Stmt.eval]
    rfl
  have retMalformed : Stmt.eval (fuel+1) t c b malformedStmt=
      pure (.returned b [.bytes GetterEarly.malformedBytes]) := by
    rw [Stmt.eval]
    rfl
  have run : Stmt.evalList (fuel+2) t c b branchSteps=
      pure (.returned b [.bytes (namedBytes count answer bs)]) := by
    change Stmt.evalList _ _ _ _ [_ , _]=_
    by_cases zero : answer=0
    · have eq1 : Inv40.Reads c b zeroExpr 1 := by
        rw [ite_eq_left zero] at eqRead
        exact eqRead
      have observed : Expr.eval c b zeroExpr=pure (.word 1,b) := by
        change Expr.evalFuel (zeroExpr.orderFuel+1) c b zeroExpr=_
        exact eq1 _ (Nat.le_succ _)
      have branch : Stmt.eval (fuel+2) t c b (.ifElse zeroExpr invalidStmt .skip)=
          pure (.returned b [.bytes GetterEarly.invalidBytes]) := by
        rw [Inv32Blocks.branch (fuel+1) t c b _ _ _ true observed]
        exact retInvalid
      rw [namedBytes,ite_eq_left zero]
      exact Inv32FloorFastPath.stop _ _ _ _ _ _ _ _ branch
    · have eq0 : Inv40.Reads c b zeroExpr 0 := by
        rw [ite_eq_right zero] at eqRead
        exact eqRead
      have observed : Expr.eval c b zeroExpr=pure (.word 0,b) := by
        change Expr.evalFuel (zeroExpr.orderFuel+1) c b zeroExpr=_
        exact eq0 _ (Nat.le_succ _)
      have skipZero : Stmt.eval (fuel+2) t c b (.ifElse zeroExpr invalidStmt .skip)=pure (.normal b) := by
        rw [Inv32Blocks.branch (fuel+1) t c b _ _ _ false observed]
        change Stmt.eval _ _ _ _ .skip=_
        rw [Stmt.eval]
      apply (Inv32FloorStart.seqStep _ _ _ _ _ _ _ skipZero).trans
      rw [namedBytes,ite_eq_right zero]
      by_cases over : count<answer
      · have gt1 : Inv40.Reads c b overExpr 1 := by
          rw [ite_eq_left over] at gtRead
          exact gtRead
        have observedGt : Expr.eval c b overExpr=pure (.word 1,b) := by
          change Expr.evalFuel (overExpr.orderFuel+1) c b overExpr=_
          exact gt1 _ (Nat.le_succ _)
        have branch : Stmt.eval (fuel+2) t c b (.ifElse overExpr malformedStmt labelStmt)=
            pure (.returned b [.bytes GetterEarly.malformedBytes]) := by
          rw [Inv32Blocks.branch (fuel+1) t c b _ _ _ true observedGt]
          exact retMalformed
        rw [ite_eq_left over]
        exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ branch
      · have inside : answer-1<count := by omega
        have indexFit : answer-1<R := lt_of_le_of_lt (Nat.sub_le ..) A
        have load := labelStorage c b q (answer-1) count bs fields indexFit C inside stored (bytes (by omega) (by omega))
        have read := labelEval c b q answer bs A (by omega)
          (by simpa only [b,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?] using qLook)
          (by simpa only [b,Runtime.pushScope,Runtime.lookupLocal?,LocalEnv.lookup?,Frame.lookup?] using aLook) load
        have values : Expr.evalReturnList c b [labelExpr.value]=pure ([.bytes bs],b) := by
          change (do let (x,z) ← Expr.eval c b labelExpr.value;pure ([x],z))=_
          rw [read]
          rfl
        have retLabel : Stmt.eval (fuel+1) t c b labelStmt=pure (.returned b [.bytes bs]) := by
          rw [Stmt.eval]
          dsimp only
          rw [values]
          rfl
        have gt0 : Inv40.Reads c b overExpr 0 := by
          rw [ite_eq_right over] at gtRead
          exact gtRead
        have observedGt : Expr.eval c b overExpr=pure (.word 0,b) := by
          change Expr.evalFuel (overExpr.orderFuel+1) c b overExpr=_
          exact gt0 _ (Nat.le_succ _)
        have branch : Stmt.eval (fuel+2) t c b (.ifElse overExpr malformedStmt labelStmt)=pure (.returned b [.bytes bs]) := by
          rw [Inv32Blocks.branch (fuel+1) t c b _ _ _ false observedGt]
          exact retLabel
        rw [ite_eq_right over]
        exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ branch
  change Stmt.eval _ _ _ _ (.block branchSteps)=_
  rw [Stmt.eval]
  dsimp only
  rw [run]
  rfl
#print axioms branchExecution
end Inv45.CategoricalName
