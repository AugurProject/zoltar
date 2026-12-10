import Inv08MainCheckpointRelease
import Inv08MainCheckpointNoop
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

set_option maxHeartbeats 1200000 in
theorem advance (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : MainPublicRelease.ExecutionReady r.state (clockWord c)) :
    let tm := clockWord c
    let paid := MainPublicRelease.value r.state tm
    Stmt.eval (n+80) model.core.table c (branchRoot r 0) advanceBody.value=
      pure (.returned (branchRoot (MainPublicRelease.afterCall c r tm) 0) [.word paid]) := by
  let t := model.core.table
  let tm := clockWord c
  let paid := MainPublicRelease.value r.state tm
  let finish := atRelease (MainPublicRelease.afterCall c r tm) tm paid
  have Z0 := Inv32FloorStart.zero (n+78) t c (advanceRoot r) hoist
  have C := castBlock (n+73) c r h.resolution.preview.time
  have read := MainExpiry.local48 c (hoisted r tm) hoist tm h.resolution.preview.time rfl
  have castOnce := MainClone.castBits read 48 (by decide) (by decide) h.resolution.preview.time
  have castTwice := MainClone.castBits castOnce 48 (by decide) (by decide) h.resolution.preview.time
  have V := Inv32Hoist.declEval (n+78) t c (hoisted r tm) viewed .uint256
    (Expiry.uint48 (Expiry.uint48 (Expiry.w48 hoist))).value tm (castTwice _ (Nat.le_succ _)) rfl
  have Z1 := Inv32FloorStart.zero (n+78) t c (atView r tm) hoist
  have R' := releaseBlock n c r fields clone h
  have Q := Inv32CompareValues.retOne (n+78) t c finish (wvar hoist).value paid
    (ReleaseQuote.readClean (localReads c finish hoist paid rfl) h.sum _ (Nat.le_succ _))
  have sequence : Stmt.evalList (n+79) t c (advanceRoot r)
      (advanceSteps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value))=pure (.returned finish [.word paid]) :=
    (Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ V).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z1).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ R').trans
    (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ Q)))))
  have run := Inv32FloorFastPath.blockReturned (n+79) t c (branchRoot r 0) finish
    (advanceSteps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value)) [.word paid] sequence
  exact run.trans (congrArg (fun rt => (pure (.returned rt [.word paid]) : SolI Result))
    (advancedPop (MainPublicRelease.afterCall c r tm) tm paid))

end Inv08.MainCheckpoint
