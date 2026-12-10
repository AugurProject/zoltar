import Inv08MainPreviewOutput
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPreview
set_option maxHeartbeats 1000000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state base tm) :
    let id := q r.state base tm
    body.value.eval (n+63) model.core.table c (r.withFrame (frame base tm 0))=
      pure (.returned (r.withFrame (frame base tm id)) [.word (payout r.state base tm),.word id]) := by
  let t := model.core.table
  let src := r.withFrame (frame base tm 0)
  let id := q r.state base tm
  let vs := [Value.word (payout r.state base tm),.word id]
  have F := clock (n+60) t c (root base r tm 0) base tm fields rfl h
  have Z := Inv32FloorStart.zero (n+60) t c (root base r tm 0) tmp
  have call := findExec (n+1) c r base tm h
  have put := Inv32Assign.scalarCast (n+60) t c (temp base r tm 0 id) (temp base r tm id id) "expiredId" 0 id _ _ _ rfl
    (MainExpiry.local48 c _ tmp _ h.qFit rfl _ (Nat.le_succ _)) (by preview_write)
  have tail := outputExec (n+52) c r base tm h
  have inside : (block steps).value.eval (n+62) t c src.pushScope=
      pure (.returned (r.withFrame (frame base tm id)).pushScope vs) :=
    Inv32FloorFastPath.blockReturned _ _ _ _ (temp base r tm id id) _ _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ F).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ Z).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ call).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ put).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ tail)))))
  have P := Inv32Assign.scalarCast (n+61) t c src.pushScope src.pushScope "until" tm tm _ _ _ rfl
    (MainExpiry.local48 c _ "until" tm h.time rfl _ (Nat.le_succ _)) (by dsimp [src];preview_write)
  have S : Stmt.eval (n+62) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32FloorFastPath.blockReturned _ _ _ _ (r.withFrame (frame base tm id)).pushScope _ _
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ P).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans
    (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inside)))))

#print axioms execute
end Inv08.MainPreview
