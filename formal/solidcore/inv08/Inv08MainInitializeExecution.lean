import Inv08MainInitializeSteps
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainInitialize

def afterCall (c : Context) (r : Runtime) (dp dr : Nat) :=
  {MainClone.post c r with state:=initializedState r.state dp dr (clockWord c)}

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (dp dr : Nat)
    (fields : c.storageFields=model.core.context.storageFields)
    (clone : MainClone.Clone c r) (fresh : MainPreview.durationAt r.state 1=0)
    (pf : dp<2^48) (rf : dr<2^48) (pp : 0<dp) (rp : 0<dr) (tf : clockWord c<2^48) :
    Stmt.eval (n+65) model.core.table c (entry r dp dr) body.value=
      pure (.normal (entry (afterCall c r dp dr) dp dr)) := by
  let t := model.core.table
  let src := entry r dp dr
  let copied := MainClone.post c r
  let dst := entry (afterCall c r dp dr) dp dr
  have auth := MainCloneAuthority.authorized (n+5) c (root r dp dr) clone
  have commute : MainClone.post c (root r dp dr)=root copied dp dr := rfl
  rw [commute] at auth
  have run := runSteps (n+3) c copied dp dr fields fresh pf rf pp rp tf
  change Stmt.eval (n+61) t c (root copied dp dr) (block steps).value=
    pure (.normal (root (afterCall c r dp dr) dp dr)) at run
  have cap := Inv32Internal.capture _ _ _ _ _ [] _ run
  change Stmt.eval (n+62) t c (root copied dp dr) captured.value=
    pure (.normal (root (afterCall c r dp dr) dp dr)) at cap
  have nilStep : Stmt.evalList (n+62) t c (root (afterCall c r dp dr) dp dr) []=
      pure (.normal (root (afterCall c r dp dr) dp dr)) := by rw [Stmt.evalList]
  have M := Inv32Hoist.block (n+62) t c src.pushScope.pushScope
    (root (afterCall c r dp dr) dp dr) _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ auth).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] cap).trans nilStep))
  change Stmt.eval (n+63) t c src.pushScope.pushScope modifiers.value=pure (.normal dst.pushScope.pushScope) at M
  have N := Inv32Hoist.block (n+63) t c src.pushScope dst.pushScope.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] M).trans (by rw [Stmt.evalList]))
  have popped : dst.pushScope.pushScope.popScope=dst.pushScope := by
    simp only [Runtime.pushScope,Runtime.popScope,List.drop_succ_cons,List.drop_zero]
  rw [popped] at N
  have A0 := Inv32Assign.scalarCast (n+63) t c src.pushScope src.pushScope
    "purchaseFeePeriod" dp dp .uintCleanup 48 (varP "purchaseFeePeriod").value rfl
    (MainExpiry.local48 c src.pushScope "purchaseFeePeriod" dp pf rfl _ (Nat.le_succ _)) (by
      simp [src,entry,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.assign?,Frame.lookup?,Value.coerceLike?])
  have A1 := Inv32Assign.scalarCast (n+63) t c src.pushScope src.pushScope
    "resolutionFeePeriod" dr dr .uintCleanup 48 (varP "resolutionFeePeriod").value rfl
    (MainExpiry.local48 c src.pushScope "resolutionFeePeriod" dr rf rfl _ (Nat.le_succ _)) (by
      simp [src,entry,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.assign?,Frame.lookup?,Value.coerceLike?])
  exact Inv32Hoist.block (n+64) t c src dst.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A1).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] N).trans (by rw [Stmt.evalList]))))

#print axioms execute
end Inv08.MainInitialize
