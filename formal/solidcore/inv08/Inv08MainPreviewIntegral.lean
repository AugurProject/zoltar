import Inv08MainPreviewAmountFrames
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPreview
open MainExpiry
set_option maxHeartbeats 1000000 in
theorem integralExec (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (h : Ready r.state base tm) :
    let id := q r.state base tm
    integral.value.eval (n+6) model.core.table c (withCursor base r tm id 0)=
      pure (.normal (withCursor base r tm id (payout r.state base tm))) := by
  let t := model.core.table
  let id := q r.state base tm
  let result := value r.state base tm
  let paid := payout r.state base tm
  let inside := (withCursor base r tm id 0).pushScope
  let pre := integralResult base r tm id 0 0
  let after := integralResult base r tm id 0 result
  let final := integralResult base r tm id paid result
  have A := aliasEval (n+4) t c inside a0 "schedule" base rfl
  have B := Inv32Hoist.declEval (n+4) t c (integralRef base r tm id 0) a1 .uint256 _ tm
    (MainExpiry.local48 c _ "until" tm h.time rfl _ (Nat.le_succ _)) (by rfl)
  have C := Inv32Hoist.declEval (n+4) t c (integralTime base r tm id 0) a2 .uint256 _ id
    (MainExpiry.local48 c _ "expiredId" id h.qFit rfl _ (Nat.le_succ _)) (by rfl)
  have Z := Inv32FloorStart.zero (n+4) t c (integralId base r tm id 0) ie
  have call := MainIntegral.call n c pre base tm id a0 a1 a2 [ie] rfl rfl rfl h.time h.qFit h.rateOrder h.fits
  have store : internalCallAssign pre [ie] [.word result]=pure (.normal after) := by
    dsimp [pre,after]
    amount_write
  have cap := Inv32Internal.capture _ _ _ _ _ [ie] _ (call.trans store)
  have quoteRead := quoteEval c after result (cursorAt r.state base) (durationAt r.state base)
    h.fits h.cursor (durationWord _ _) h.duration rfl rfl rfl
  have S := Inv32Assign.scalarCast (n+4) t c after final out0 0 paid _ _ _ rfl
    (quoteRead _ (Nat.le_succ _)) (by dsimp [after,final];amount_write)
  exact Inv32Hoist.block _ _ _ _ final _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ B).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ cap).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] S).trans (by rw [Stmt.evalList])))))))

#print axioms integralExec
end Inv08.MainPreview
