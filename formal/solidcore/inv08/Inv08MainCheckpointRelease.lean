import Inv08MainCheckpointClock
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainCheckpoint

macro "checkpoint_release_write" : tactic => `(tactic|
  simp [releaseResult,releaseArg,atRelease,atView,castResult,castArg,hoisted,advanceRoot,branchRoot,root,entry,frame,
    hoist,viewed,a0,castRet,releaseRet,
    MainPublicRelease.afterCall,MainClone.post,MainClone.bytes,Runtime.allocMemory,
    internalCallAssign,Runtime.assignNamedValuesRef?,Runtime.assignLocalRefAware?,
    Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
    LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])

set_option maxHeartbeats 1200000 in
theorem releaseBlock (n : Nat) (c : Context) (r : Runtime)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : MainPublicRelease.ExecutionReady r.state (clockWord c)) :
    let tm := clockWord c
    let paid := MainPublicRelease.value r.state tm
    Stmt.eval (n+79) model.core.table c (atRelease r tm 0) releaseCall.value=
      pure (.normal (atRelease (MainPublicRelease.afterCall c r tm) tm paid)) := by
  let t := model.core.table
  let tm := clockWord c
  let paid := MainPublicRelease.value r.state tm
  let pre := releaseResult r tm 0 0
  let quoted := releaseResult (MainPublicRelease.afterCall c r tm) tm 0 paid
  let finish := releaseResult (MainPublicRelease.afterCall c r tm) tm paid paid
  have A := Inv32Hoist.declEval (n+77) t c (atRelease r tm 0).pushScope a0 .uint256 _ tm
    (MainExpiry.local48 c _ viewed tm h.resolution.preview.time rfl _ (Nat.le_succ _)) rfl
  have Z := Inv32FloorStart.zero (n+77) t c (releaseArg r tm 0) releaseRet
  have C := MainPublicRelease.call n c pre tm a0 [releaseRet] rfl fields clone h (Nat.le_refl _)
  have store : internalCallAssign (MainPublicRelease.afterCall c pre tm) [releaseRet]
      [.word (MainPublicRelease.value pre.state tm)]=pure (.normal quoted) := by
    dsimp only [pre,quoted,paid]
    checkpoint_release_write
    rfl
  have cap := Inv32Internal.capture _ _ _ _ _ [releaseRet] _ (C.trans store)
  have P := Inv32Temps.copy (n+77) t c quoted finish hoist releaseRet 0 paid rfl rfl
    (by dsimp only [quoted,finish,paid];checkpoint_release_write)
  have nilStep : Stmt.evalList (n+78) t c finish []=pure (.normal finish) := by rw [Stmt.evalList]
  have sequence : Stmt.evalList (n+78) t c (atRelease r tm 0).pushScope
      (releaseSteps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value))=pure (.normal finish) :=
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] P).trans nilStep))))

  have run := Inv32Hoist.block (n+78) t c (atRelease r tm 0) finish
    (releaseSteps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value)) sequence
  exact run.trans (congrArg (fun rt => (pure (.normal rt) : SolI Result))
    (releaseResultPop (MainPublicRelease.afterCall c r tm) tm paid paid))

end Inv08.MainCheckpoint
