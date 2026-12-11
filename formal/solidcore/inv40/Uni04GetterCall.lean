import Uni04GetterFrames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni04

theorem capturedHelper (n : Nat) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    Stmt.eval (n+8) model.core.table c (callState r parent outcome 0 0) callCaptured.value=
      pure (.normal (callState r parent outcome 0 (childId parent outcome))) := by
  have run := libraryCall n c (callState r parent outcome 0 0) parent outcome a0 a1 [retName]
    parentFit outcomeFit (callParent r parent outcome 0 0) (callOutcome r parent outcome 0 0)
  have assign : internalCallAssign (callState r parent outcome 0 0) [retName] [.word (childId parent outcome)]=
      pure (.normal (callState r parent outcome 0 (childId parent outcome))) := by
    simp [internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
      writeReturn]
  exact Inv32Internal.capture _ _ _ _ _ _ _ (run.trans assign)

theorem helperBlock (n : Nat) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    Stmt.eval (n+9) model.core.table c (waiting r parent outcome 0) helperCall.value=
      pure (.normal (waiting r parent outcome (childId parent outcome))) := by
  let table := model.core.table
  have first := Inv32Hoist.declEval (n+7) table c (argsRoot r parent outcome 0) a0 .uint256
    (u248 "universeId").value parent
    (read248 c (argsRoot r parent outcome 0) "universeId" parent parentFit (argsParent r parent outcome 0)) rfl
  have second := Inv32Temps.temp (n+7) table c (with0 r parent outcome 0) a1 "outcomeIndex" outcome
    outcomeFit (argsOutcome r parent outcome 0)
  have third := Inv32FloorStart.zero (n+7) table c (with1 r parent outcome 0) retName
  have fourth := capturedHelper n c r parent outcome parentFit outcomeFit
  have fifth := Inv32Temps.copy (n+7) table c
    (callState r parent outcome 0 (childId parent outcome))
    (callState r parent outcome (childId parent outcome) (childId parent outcome)) tmp retName 0 (childId parent outcome)
    (callTmp r parent outcome 0 _) (callReturn r parent outcome 0 _) (writeTmp r parent outcome 0 _ _)
  change Stmt.eval (n+8) table c (argsRoot r parent outcome 0)
    (.varDecl .uint256 a0 (some (u248 "universeId").value))=pure (.normal (with0 r parent outcome 0)) at first
  change Stmt.eval (n+8) table c (with0 r parent outcome 0)
    (.varDecl .uint256 a1 (some (wvar "outcomeIndex").value))=pure (.normal (with1 r parent outcome 0)) at second
  change Stmt.eval (n+8) table c (with1 r parent outcome 0)
    (.varDecl .uint256 retName none)=pure (.normal (callState r parent outcome 0 0)) at third
  change Stmt.eval (n+8) table c (callState r parent outcome 0 0) callCaptured.value=
    pure (.normal (callState r parent outcome 0 (childId parent outcome))) at fourth
  have actions : Stmt.evalList (n+8) table c (argsRoot r parent outcome 0)
      [.varDecl .uint256 a0 (some (u248 "universeId").value),
        .varDecl .uint256 a1 (some (wvar "outcomeIndex").value),.varDecl .uint256 retName none,
        callCaptured.value,.assign (.var tmp) (.var retName)]=
      pure (.normal (callState r parent outcome (childId parent outcome) (childId parent outcome))) := by
    rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ first,
      Inv32FloorStart.seqStep _ _ _ _ _ _ _ second,Inv32FloorStart.seqStep _ _ _ _ _ _ _ third,
      Inv32FloorStart.seqStep _ _ _ _ _ _ _ fourth,Inv32FloorStart.seqStep _ _ _ _ _ _ _ fifth]
    rw [Stmt.evalList]
  have wrapped := Inv32Hoist.block (n+8) table c (waiting r parent outcome 0)
    (callState r parent outcome (childId parent outcome) (childId parent outcome)) _ actions
  rw [callPop] at wrapped
  change Stmt.eval (n+9) table c (waiting r parent outcome 0)
    (.block [.varDecl .uint256 a0 (some (u248 "universeId").value),
      .varDecl .uint256 a1 (some (wvar "outcomeIndex").value),.varDecl .uint256 retName none,
      callCaptured.value,.assign (.var tmp) (.var retName)])=_
  exact wrapped

end Uni04
