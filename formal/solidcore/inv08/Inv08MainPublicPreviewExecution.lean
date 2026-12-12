import Inv08MainPublicPreviewPhase
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPublicPreview
open MainExpiry MainPreview

private theorem appendNormal (n : Nat) (t : FunctionTable) (c : Context)
    (head tail : List Stmt) (r next : Runtime)
    (run : Stmt.evalList n t c r head = pure (.normal next)) :
    Stmt.evalList n t c r (head ++ tail) = Stmt.evalList n t c next tail := by
  induction head generalizing r with
  | nil =>
    rw [Stmt.evalList] at run
    cases run
    rfl
  | cons s rest ih =>
    simp only [List.cons_append, Stmt.evalList] at run ⊢
    cases h : Stmt.eval n t c r s with
    | done out =>
      cases out with
      | error e => rw [h] at run; cases run
      | ok v =>
        rw [h] at run
        cases v <;> first | exact ih _ run | cases run
    | request _ _ => rw [h] at run; cases run

def final (r : Runtime) (tm : Nat) := results (begin r tm true) true tm
  (phaseAmount r tm true) (phaseAmount r tm true) (phaseId r tm true)

theorem totalRead (c : Context) (r : Runtime) (tm : Nat) (h : Ready r.state tm) :
    Inv40.Reads c (final r tm) total.value (value r.state tm) := by
  have pWord : payout r.state 1 tm<R :=
    lt_of_le_of_lt (le_trans (Nat.div_le_self _ _) (Nat.sub_le _ _)) h.purchase.fits
  have rWord : payout r.state 5 tm<R :=
    lt_of_le_of_lt (le_trans (Nat.div_le_self _ _) (Nat.sub_le _ _)) h.resolution.fits
  have P := ReleaseQuote.readClean (localReads c (final r tm) "purchase" (payout r.state 1 tm) rfl) pWord
  have Q := ReleaseQuote.readClean (localReads c (final r tm) "resolution" (payout r.state 5 tm) rfl) rWord
  have sum := ReleaseQuote.binary P Q .add (by intro h;cases h) (by intro h;cases h)
    (Inv40.addWords c.checked _ _ h.sum)
  exact ReleaseQuote.readClean (ReleaseQuote.readClean sum h.sum) h.sum

set_option maxHeartbeats 1200000 in
theorem execute (n : Nat) (c : Context) (r : Runtime) (tm : Nat)
    (fields : c.storageFields=model.core.context.storageFields) (h : Ready r.state tm) :
    body.value.eval (n+67) model.core.table c (r.withFrame (frame tm))=
      pure (.returned (r.withFrame (frame tm)) [.word (value r.state tm)]) := by
  let t := model.core.table
  let src := r.withFrame (frame tm)
  have P := phaseExec n c r tm false fields h
  have Q := phaseExec n c r tm true fields h
  change Stmt.evalList (n+65) t c (root r tm) ((phase "purchase" 0).map (·.value))=pure (.normal (begin r tm true)) at P
  change Stmt.evalList (n+65) t c (begin r tm true) ((phase "resolution" 1).map (·.value))=pure (.normal (final r tm)) at Q
  have R' := Inv32CompareValues.retOne (n+64) t c (final r tm) total.value (value r.state tm)
    (totalRead c r tm h _ (Nat.le_succ _))
  have insideList : Stmt.evalList (n+65) t c (root r tm) (steps.map (·.value))=
      pure (.returned (final r tm) [.word (value r.state tm)]) := by
    change Stmt.evalList (n+65) t c (root r tm)
      ((phase "purchase" 0).map (·.value) ++ ((phase "resolution" 1).map (·.value) ++ [(ret total).value]))=_
    rw [appendNormal _ _ _ _ _ _ _ P,appendNormal _ _ _ _ _ _ _ Q]
    exact Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ R'
  have inside : (block steps).value.eval (n+66) t c src.pushScope=
      pure (.returned src.pushScope [.word (value r.state tm)]) :=
    Inv32FloorFastPath.blockReturned _ _ _ _ (final r tm) _ _ insideList
  have C := Inv32Assign.scalarCast (n+65) t c src.pushScope src.pushScope "until" tm tm _ _ _ rfl
    (MainExpiry.local48 c _ "until" tm h.purchase.time rfl _ (Nat.le_succ _)) (by dsimp [src];public_preview_write)
  have S : Stmt.eval (n+66) t c src.pushScope .skip=pure (.normal src.pushScope) := by rw [Stmt.eval]
  exact Inv32FloorFastPath.blockReturned _ _ _ _ src.pushScope _ _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ S).trans (Inv32FloorFastPath.stop _ _ _ _ _ _ [] _ inside)))

#print axioms execute
end Inv08.MainPublicPreview
