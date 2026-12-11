import Uni04Frames
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv32Shapes Inv03.Bodies
namespace Uni04

theorem libraryExecute (n : Nat) (table : FunctionTable) (c : Context) (r : Runtime) (parent outcome : Nat)
    (parentFit : parent<2^248) (outcomeFit : outcome<R) :
    Stmt.eval (n+6) table c (entry r parent outcome) libraryBody.value=
      pure (.returned (entry r parent outcome) [.word (childId parent outcome)]) := by
  have declared := digestDecl (n+2) table c (leaf r parent outcome) parent outcome
    (leafParent r parent outcome) (leafOutcome r parent outcome)
  have returned := returnDigest (n+2) table c (loaded r parent outcome) (hashWord parent outcome)
    (loadedDigest r parent outcome)
  have identity : hashWord parent outcome%2^248=childId parent outcome := normalTrunc _
  rw [identity] at returned
  have steps : Stmt.evalList (n+3) table c (leaf r parent outcome) (seq librarySteps).value=
      pure (.returned (loaded r parent outcome) [.word (childId parent outcome)]) := by
    change Stmt.evalList (n+3) table c (leaf r parent outcome)
      [.varDecl (.fixedBytes 32) digest (some (hash pair).value),.returnValues [answer.value]]=_
    rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ declared]
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ returned
  have inside := Inv32FloorFastPath.blockReturned (n+3) table c (inner r parent outcome)
    (loaded r parent outcome) (seq librarySteps).value [.word (childId parent outcome)] steps
  rw [loadedPop] at inside
  have singleton := Inv32FloorFastPath.stop (n+4) table c (inner r parent outcome)
    (inner r parent outcome) (block librarySteps).value [] [.word (childId parent outcome)] inside
  have middle := Inv32FloorFastPath.blockReturned (n+4) table c (outer r parent outcome)
    (inner r parent outcome) [(block librarySteps).value] [.word (childId parent outcome)] singleton
  have rest : Stmt.eval (n+5) table c (outer r parent outcome) (.block [(block librarySteps).value])=
      pure (.returned (outer r parent outcome) [.word (childId parent outcome)]) := by
    simpa only [inner,scopePop] using middle
  have first := Inv32Assign.scalarCast (n+4) table c (outer r parent outcome) (outer r parent outcome)
    "universeId" parent parent .uintCleanup 248 (.var "universeId") (outerParent r parent outcome)
    (read248 c (outer r parent outcome) "universeId" parent parentFit (outerParent r parent outcome))
    (writeParent r parent outcome)
  have second := Inv32FloorFastPath.cleanParamExec (n+4) table c (outer r parent outcome) "outcomeIndex"
    outcome outcomeFit (outerOutcome r parent outcome) (writeOutcome r parent outcome)
  dsimp only [Inv32FloorFastPath.cleanParam] at second
  have skip : Stmt.eval (n+5) table c (outer r parent outcome) .skip=pure (.normal (outer r parent outcome)) := by
    rw [Stmt.eval]
  have all : Stmt.evalList (n+5) table c (outer r parent outcome)
      [(assign "universeId" (u248 "universeId")).value,(param "outcomeIndex").value,
        .skip,(.block [(block librarySteps).value])]=
      pure (.returned (outer r parent outcome) [.word (childId parent outcome)]) := by
    change Stmt.evalList (n+5) table c (outer r parent outcome)
      [.assign (.var "universeId") (.castOp .uintCleanup 248 (.var "universeId")),
        .assign (.var "outcomeIndex") (.castOp .uintCleanup 256 (.var "outcomeIndex")),
        .skip,.block [(block librarySteps).value]]=_
    rw [Inv32FloorStart.seqStep _ _ _ _ _ _ _ first,
      Inv32FloorStart.seqStep _ _ _ _ _ _ _ second,Inv32FloorStart.seqStep _ _ _ _ _ _ _ skip]
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ rest
  have final := Inv32FloorFastPath.blockReturned (n+5) table c (entry r parent outcome)
    (outer r parent outcome) _ [.word (childId parent outcome)] all
  change Stmt.eval (n+6) table c (entry r parent outcome)
    (.block [(assign "universeId" (u248 "universeId")).value,(param "outcomeIndex").value,
      .skip,.block [(block librarySteps).value]])=_
  simpa only [outer,scopePop] using final

end Uni04
