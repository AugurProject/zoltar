import Inv08MainPublicReleaseClock
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

theorem totalRead (c : Context) (r : Runtime) (tm : Nat) (h : ExecutionReady r.state tm) :
    Inv40.Reads c (purchaseDone r tm) total.value (value r.state tm) := by
  have pWord := MainRelease.payoutWord h.purchase
  have rWord := MainRelease.payoutWord h.resolution
  have P := ReleaseQuote.readClean (localReads c (purchaseDone r tm) second
    (payout (afterResolution r.state tm) 1 tm) rfl) pWord
  have Q := ReleaseQuote.readClean (localReads c (purchaseDone r tm) saved (payout r.state 5 tm) rfl) rWord
  have sum := ReleaseQuote.binary P Q .add (by intro h;cases h) (by intro h;cases h)
    (Inv40.addWords c.checked _ _ h.sum)
  exact ReleaseQuote.readClean (ReleaseQuote.readClean sum h.sum) h.sum

set_option maxHeartbeats 1200000 in
theorem runBody (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (h : ExecutionReady r.state tm) (current : tm≤EnvWord.blockTimestamp.eval c) :
    Stmt.eval (n+72) model.core.table c (root r tm 0) (block steps).value=
      pure (.normal (completed r tm)) := by
  let t := model.core.table
  have word : EnvWord.blockTimestamp.eval c<R := Nat.mod_lt _ (by decide)
  have T := currentTime (n+70) t c (start r tm) tm current word rfl
  have Z0 := Inv32FloorStart.zero (n+70) t c (start r tm) first
  have R' := resolutionPhase n c r tm fields h.resolution
  have saved := Inv32Temps.temp (n+70) t c (resolutionDone r tm) MainPublicRelease.saved first
    (payout r.state 5 tm) (MainRelease.payoutWord h.resolution) rfl
  have Z1 := Inv32FloorStart.zero (n+70) t c (savedResolution r tm) second
  have P := purchasePhase n c r tm fields h.purchase
  have A := Inv32Assign.scalarCast (n+70) t c (purchaseDone r tm) (output r tm (value r.state tm))
    "ethAmount" 0 (value r.state tm) .uintCleanup 256 (Inv03.Bodies.clean (Inv32Shapes.Expr_binary Inv32Shapes.BinaryOp_add
      (Inv03.Bodies.wvar second) (Inv03.Bodies.wvar MainPublicRelease.saved))).value rfl
    (totalRead c r tm h _ (Nat.le_succ _)) (by
      simp [output,purchaseDone,purchaseNamed,savedResolution,resolutionDone,resolutionNamed,start,
        root,entry,frame,first,second,MainPublicRelease.saved,
        Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.declareLocal,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.declare,LocalEnv.lookup?,LocalEnv.assign?,Frame.lookup?,Frame.assign?,Value.coerceLike?])
  have C := clockWrite (n+70) c (output r tm (value r.state tm)) tm fields rfl h.resolution.preview.time
  change Stmt.eval (n+71) t c (output r tm (value r.state tm)) setClock.value=pure (.normal (finished r tm)) at C
  have nilStep : Stmt.evalList (n+71) t c (finished r tm) []=pure (.normal (finished r tm)) := by
    rw [Stmt.evalList]
  have sequence : Stmt.evalList (n+71) t c (start r tm) (steps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value))=pure (.normal (finished r tm)) :=
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ T).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z0).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ R').trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ saved).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z1).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] C).trans nilStep))))))))

  have run := Inv32Hoist.block (n+71) t c (root r tm 0) (finished r tm) (steps.map (fun (p : Inv32Shapes.Pattern Source.Stmt) => p.value)) sequence
  exact run.trans (congrArg (fun rt => (pure (.normal rt) : SolI Result)) (finishedPop r tm))

end Inv08.MainPublicRelease
