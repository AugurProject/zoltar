import Inv08MainFundingSteps
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainFunding
open MainExpiry MainPreview
private theorem pb {α β : Type} (value : α) (next : α → SolI β) : pure value >>= next=next value := rfl

theorem kindValue (checked : Bool) (kind : Nat) (fit : kind<2^8) :
    uintCleanup? checked 8 (.word kind)=.ok (.word kind) := by
  have word : kind<R := lt_trans fit (by decide)
  norm_num at fit
  simp [uintCleanup?,uintCast?,Value.forceAbiLazy,Value.asStorageWord?,
    show Shared.norm kind=kind from Nat.mod_eq_of_lt word,Nat.not_le_of_gt fit,Nat.mod_eq_of_lt fit,Bind.bind,Except.bind]

theorem kindRead (c : Context) (r : Runtime) (kind : Nat) (fit : kind<2^8)
    (found : r.lookupLocal? "kind"=some (.word kind)) :
    Inv40.Reads c r (.castOp .uintCleanup 8 (.var "kind")) kind := by
  have raw := localReads c r "kind" kind found
  intro fuel enough
  change 2≤fuel at enough
  cases fuel with
  | zero => omega
  | succ n =>
    rw [Expr.evalFuel,raw n (by change 1≤n;omega)]
    simp only [pb]
    change (do let value ← liftM (uintCleanup? c.checked 8 (.word kind));pure (value,r) : SolI (Source.Value × Runtime))=_
    rw [kindValue c.checked kind fit]
    rfl

def afterCall (c : Context) (r : Runtime) (kind amount : Nat) (previous : Record) :=
  post (MainClone.post c r) kind amount previous

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (kind amount : Nat) (previous : Record)
    (fields : c.storageFields=model.core.context.storageFields) (clone : MainClone.Clone c r)
    (inside : kind<2) (current : clockWord c=throughAt r.state) (h : Ready r.state kind amount previous) :
    Stmt.eval (n+65) model.core.table c (entry r kind amount) body.value=
      pure (.normal (entry (afterCall c r kind amount previous) kind amount)) := by
  let t := model.core.table
  let src := entry r kind amount
  let copied := MainClone.post c r
  let dst := entry (afterCall c r kind amount previous) kind amount
  have auth := MainCloneAuthority.authorized (n+5) c (root r kind amount) clone
  have commute : MainClone.post c (root r kind amount)=root copied kind amount := rfl
  rw [commute] at auth
  have run := runSteps (n+3) c copied kind amount previous fields inside current h
  change Stmt.eval (n+61) t c (root copied kind amount) (block steps).value=
    pure (.normal (root (afterCall c r kind amount previous) kind amount)) at run
  have cap := Inv32Internal.capture _ _ _ _ _ [] _ run
  change Stmt.eval (n+62) t c (root copied kind amount) captured.value=
    pure (.normal (root (afterCall c r kind amount previous) kind amount)) at cap
  have nilStep : Stmt.evalList (n+62) t c (root (afterCall c r kind amount previous) kind amount) []=
      pure (.normal (root (afterCall c r kind amount previous) kind amount)) := by rw [Stmt.evalList]
  have M := Inv32Hoist.block (n+62) t c src.pushScope.pushScope
    (root (afterCall c r kind amount previous) kind amount) _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ auth).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] cap).trans nilStep))
  change Stmt.eval (n+63) t c src.pushScope.pushScope modifiers.value=pure (.normal dst.pushScope.pushScope) at M
  have N := Inv32Hoist.block (n+63) t c src.pushScope dst.pushScope.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] M).trans (by rw [Stmt.evalList]))
  have popped : dst.pushScope.pushScope.popScope=dst.pushScope := by
    simp only [Runtime.pushScope,Runtime.popScope,List.drop_succ_cons,List.drop_zero]
  rw [popped] at N
  have A0 := Inv32Assign.scalarCast (n+63) t c src.pushScope src.pushScope "kind" kind kind .uintCleanup 8
    (.var "kind") rfl (kindRead c src.pushScope kind (lt_trans inside (by decide)) rfl _ (Nat.le_succ _)) (by
      simp [src,entry,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.assign?,Frame.lookup?,Value.coerceLike?])
  have A1 := Inv32Assign.scalarCast (n+63) t c src.pushScope src.pushScope "ethAmount" amount amount .uintCleanup 256
    (.var "ethAmount") rfl (ReleaseQuote.readClean (localReads c src.pushScope "ethAmount" amount rfl)
      h.amountWord _ (Nat.le_succ _)) (by
      simp [src,entry,frame,Runtime.assignLocal?,Runtime.lookupLocal?,Runtime.withFrame,Runtime.pushScope,
        LocalEnv.assign?,LocalEnv.lookup?,Frame.assign?,Frame.lookup?,Value.coerceLike?])
  exact Inv32Hoist.block (n+64) t c src dst.pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A0).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ A1).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] N).trans (by rw [Stmt.evalList]))))

#print axioms execute
end Inv08.MainFunding
