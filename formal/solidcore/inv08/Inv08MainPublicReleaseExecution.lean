import Inv08MainPublicReleaseRun
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicRelease
open MainExpiry MainPreview

set_option maxHeartbeats 1200000 in
/-- The full current release body, including its modifier and captured named return. -/
theorem execute (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (h : ExecutionReady r.state tm)
    (current : tm≤EnvWord.blockTimestamp.eval c) :
    Stmt.eval (n+76) model.core.table c (entry r tm 0) body.value=
      pure (.normal ({MainClone.post c r with state:=finalState r.state tm}.withFrame
        (frame tm (value r.state tm)))) := by
  let t := model.core.table
  let src := entry r tm 0
  let copied := MainClone.post c r
  let dst := {copied with state:=finalState r.state tm}.withFrame (frame tm (value r.state tm))
  have auth := MainCloneAuthority.authorized (n+16) c (root r tm 0) clone
  have commute : MainClone.post c (root r tm 0)=root copied tm 0 := rfl
  rw [commute] at auth
  have B := runBody n c copied tm fields h current
  have C := Inv32Internal.capture _ _ _ _ _ ["ethAmount"] _ B
  have nilStep : Stmt.evalList (n+73) t c (completed copied tm) []=pure (.normal (completed copied tm)) := by
    rw [Stmt.evalList]
  have M := Inv32Hoist.block (n+73) t c src.pushScope.pushScope (completed copied tm) _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ auth).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] C).trans nilStep))
  change Stmt.eval (n+74) t c src.pushScope.pushScope modifiers.value=pure (.normal dst.pushScope.pushScope) at M
  have N := Inv32Hoist.block (n+74) t c src.pushScope dst.pushScope.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] M).trans (by rw [Stmt.evalList]))
  have P := Inv32Assign.scalarCast (n+74) t c src.pushScope src.pushScope "until" tm tm .uintCleanup 48 _ rfl
    (MainExpiry.local48 c _ "until" tm h.resolution.preview.time rfl _ (Nat.le_succ _))
    (by dsimp [src];public_release_write)
  have S : Stmt.eval (n+75) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32Hoist.block _ _ _ _ dst.pushScope _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] N).trans
    (by rw [Stmt.evalList];rfl))))

#print axioms execute
end Inv08.MainPublicRelease
