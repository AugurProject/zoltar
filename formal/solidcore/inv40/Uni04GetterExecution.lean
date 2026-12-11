import Uni04GetterReturn
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni04

theorem waitingTmp (r : Runtime) (parent outcome value : Nat) :
    (waiting r parent outcome value).lookupLocal? tmp=some (.word value) := by getter_lookup

theorem getterExecute (n : Nat) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    Stmt.eval (n+11) model.core.table c (entry r parent outcome) getterBody.value=
      pure (.returned (entry r parent outcome) [.word (childId parent outcome)]) := by
  let table := model.core.table
  have declared := Inv32FloorStart.zero (n+8) table c (inner r parent outcome) tmp
  change Stmt.eval (n+9) table c (inner r parent outcome) (.varDecl .uint256 tmp none)=
    pure (.normal (waiting r parent outcome 0)) at declared
  have called := helperBlock n c r parent outcome parentFit outcomeFit
  have returned := Inv32CompareValues.retOne (n+8) table c (waiting r parent outcome (childId parent outcome))
    getterAnswer.value (childId parent outcome)
    (getterAnswerRead c _ _ (childIdFits parent outcome) (waitingTmp r parent outcome _))
  have actions : Stmt.evalList (n+9) table c (inner r parent outcome)
      [.varDecl .uint256 tmp none,helperCall.value,.returnValues [getterAnswer.value]]=
      pure (.returned (waiting r parent outcome (childId parent outcome)) [.word (childId parent outcome)]) := by
    rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ declared,
      Inv32FloorStart.seqStep _ _ _ _ _ _ _ called]
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ returned
  have middle := Inv32FloorFastPath.blockReturned (n+9) table c (outer r parent outcome)
    (waiting r parent outcome (childId parent outcome)) _ [.word (childId parent outcome)] actions
  rw [waitingPop] at middle
  have first := Inv32Assign.scalarCast (n+9) table c (outer r parent outcome) (outer r parent outcome)
    "universeId" parent parent .uintCleanup 248 (.var "universeId") (outerParent r parent outcome)
    (read248 c (outer r parent outcome) "universeId" parent parentFit (outerParent r parent outcome))
    (writeParent r parent outcome)
  have second := Inv32FloorFastPath.cleanParamExec (n+9) table c (outer r parent outcome) "outcomeIndex"
    outcome outcomeFit (outerOutcome r parent outcome) (writeOutcome r parent outcome)
  dsimp only [Inv32FloorFastPath.cleanParam] at second
  have skip : Stmt.eval (n+10) table c (outer r parent outcome) .skip=pure (.normal (outer r parent outcome)) := by
    rw [Stmt.eval]
  have all : Stmt.evalList (n+10) table c (outer r parent outcome)
      [.assign (.var "universeId") (.castOp .uintCleanup 248 (.var "universeId")),
        .assign (.var "outcomeIndex") (.castOp .uintCleanup 256 (.var "outcomeIndex")),.skip,
        .block [.varDecl .uint256 tmp none,helperCall.value,.returnValues [getterAnswer.value]]]=
      pure (.returned (outer r parent outcome) [.word (childId parent outcome)]) := by
    rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ first,
      Inv32FloorStart.seqStep _ _ _ _ _ _ _ second,Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip]
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ middle
  have final := Inv32FloorFastPath.blockReturned (n+10) table c (entry r parent outcome)
    (outer r parent outcome) _ [.word (childId parent outcome)] all
  change Stmt.eval (n+11) table c (entry r parent outcome)
    (.block [.assign (.var "universeId") (.castOp .uintCleanup 248 (.var "universeId")),
      .assign (.var "outcomeIndex") (.castOp .uintCleanup 256 (.var "outcomeIndex")),.skip,
      .block [.varDecl .uint256 tmp none,helperCall.value,.returnValues [getterAnswer.value]]])=_
  simpa only [outer,scopePop] using final

end Uni04
