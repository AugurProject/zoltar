import Inv08MainReleasePreview
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainRelease
open MainExpiry MainPreview

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state base tm) :
    let id := q r.state base tm
    let paid := payout r.state base tm
    body.value.eval (n+68) model.core.table c (r.withFrame (frame base tm 0))=
      pure (.normal ({r with state:=releaseState r.state base paid id}.withFrame (frame base tm paid))) := by
  let t := model.core.table
  let src := r.withFrame (frame base tm 0)
  let id := q r.state base tm
  let paid := payout r.state base tm
  let quoted := withId base r tm paid id
  let credited := {quoted with state:=creditState r.state base paid}
  let debited := {quoted with state:=debitState (creditState r.state base paid) base paid}
  let recorded := {quoted with state:=releaseState r.state base paid id}
  let final := {r with state:=releaseState r.state base paid id}
  have Z := Inv32FloorStart.zero (n+65) t c (root base r tm 0) "expiredId"
  have P := previewExec n c r base tm fields h.preview
  have C := creditRuns (n+65) t c quoted base paid rfl rfl (payoutWord h) (creditFits h)
  have funded : paid≤outstandingAt credited.state base := by
    change paid≤outstandingAt (creditState r.state base paid) base
    rw [outstandingAfterCredit]
    exact h.funded
  have D := debitRuns (n+65) t c credited base paid rfl rfl funded (payoutWord h)
  have R' := recordRuns (n+65) t c debited base id rfl rfl h.preview.qFit
  have inside : (block steps).value.eval (n+67) t c src.pushScope=
      pure (.normal (final.withFrame (frame base tm paid)).pushScope) :=
    Inv32Hoist.block _ _ _ _ recorded _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ D).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] R').trans
      (by rw [Stmt.evalList];rfl))))))
  have T := Inv32Assign.scalarCast (n+66) t c src.pushScope src.pushScope "until" tm tm _ _ _ rfl
    (MainExpiry.local48 c _ "until" tm h.preview.time rfl _ (Nat.le_succ _)) (by dsimp [src];release_write)
  have S : Stmt.eval (n+67) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32Hoist.block _ _ _ _ (final.withFrame (frame base tm paid)).pushScope _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ T).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] inside).trans
    (by rw [Stmt.evalList])))))

#print axioms execute
end Inv08.MainRelease
