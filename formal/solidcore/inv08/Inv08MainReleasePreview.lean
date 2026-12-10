import Inv08MainReleaseFrames
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainRelease
open MainExpiry MainPreview

set_option maxHeartbeats 1000000 in
theorem previewExec (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (h : MainPreview.Ready r.state base tm) :
    let id := q r.state base tm
    let paid := payout r.state base tm
    preview.value.eval (n+66) model.core.table c (withId base r tm 0 0)=
      pure (.normal (withId base r tm paid id)) := by
  let t := model.core.table
  let id := q r.state base tm
  let paid := payout r.state base tm
  let inside := (withId base r tm 0 0).pushScope
  let pre := results base r tm 0 0 0 0
  let after := results base r tm 0 0 paid id
  let copied := results base r tm paid 0 paid id
  let final := results base r tm paid id paid id
  have B := MainPreview.aliasEval (n+64) t c inside a0 "schedule" base rfl
  have A := Inv32Hoist.declEval (n+64) t c (withRef base r tm 0 0) a1 .uint256 _ tm
    (MainExpiry.local48 c _ "until" tm h.time rfl _ (Nat.le_succ _)) (by rfl)
  have Z0 := Inv32FloorStart.zero (n+64) t c (entered base r tm 0 0) p0
  have Z1 := Inv32FloorStart.zero (n+64) t c (result0 base r tm 0 0 0) p1
  have C := MainPreview.call n c pre base tm a0 a1 [p0,p1] rfl rfl fields h
  have store : internalCallAssign pre [p0,p1] [.word paid,.word id]=pure (.normal after) := by
    dsimp [pre,after]
    release_write
  have cap := Inv32Internal.capture _ _ _ _ _ [p0,p1] _ (C.trans store)
  have P := Inv32Temps.copy (n+64) t c after copied "ethAmount" p0 0 paid rfl rfl
    (by dsimp [after,copied];release_write)
  have Q := Inv32Temps.copy (n+64) t c copied final "expiredId" p1 0 id rfl rfl
    (by dsimp [copied,final];release_write)
  exact Inv32Hoist.block _ _ _ _ final _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z1).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] Q).trans
    (by rw [Stmt.evalList]))))))))

#print axioms previewExec
end Inv08.MainRelease
