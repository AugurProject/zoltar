import Inv08MainPreviewIntegral
open SolidCore.Solidity.Source Inv32Division Inv03.Bodies
namespace Inv08.MainPreview
open MainExpiry

theorem amountExec (n : Nat) (c : Context) (r : Runtime) (base tm : Nat)
    (h : Ready r.state base tm) :
    let id := q r.state base tm
    amount.value.eval (n+8) model.core.table c (outputFrame base r tm id 0)=
      pure (.normal (outputFrame base r tm id (payout r.state base tm))) := by
  let t := model.core.table
  let id := q r.state base tm
  let paid := payout r.state base tm
  let src := (outputFrame base r tm id 0).pushScope
  let middle := (withDuration base r tm id 0).pushScope
  have durationRead := readMember c src base 0 _ (by decide) rfl (loadDuration c src base)
  have D := Inv32Hoist.declEval (n+6) t c src dur .uint256 _ (durationAt r.state base)
    (durationRead _ (Nat.le_succ _)) (by rfl)
  have cursorRead := readMember c middle base 4 _ (by decide) rfl (loadCursor c middle base)
  have C := Inv32Hoist.declEval (n+5) t c middle cursor .uint256 _ (cursorAt r.state base)
    (cursorRead _ (Nat.le_succ _)) (by rfl)
  have I := integralExec n c r base tm h
  have inner : (block [Expiry.typed cursor (memberP 4),integral]).value.eval (n+7) t c (withDuration base r tm id 0)=
      pure (.normal (withDuration base r tm id paid)) :=
    Inv32Hoist.block _ _ _ _ (withCursor base r tm id paid) _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ C).trans
      ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] I).trans (by rw [Stmt.evalList])))
  exact Inv32Hoist.block _ _ _ _ (withDuration base r tm id paid) _ ((Inv32FloorStart.seqStep _ _ _ _ _ _ _ D).trans
    ((Inv32FloorStart.seqStep _ _ _ _ _ _ [] inner).trans (by rw [Stmt.evalList])))

#print axioms amountExec
end Inv08.MainPreview
