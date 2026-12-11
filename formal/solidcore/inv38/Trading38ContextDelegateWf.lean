import Trading38ContextDelegateSuccess
import Trading38PublicDelegateWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
/-- Successful current delegated transfers preserve well-formed maps; all guards come from the call. -/
theorem actualDelegateWfAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (b : Balances) (src dst value : Nat) (out : List Source.Value)
    (xw : src<2^160) (yw : dst<2^160) (cw : c.sender<2^160) (vf : value<R) (X : A src) (Y : A dst)
    (oldFit : s.loadSlot (slot src c.sender)<R) (apart : s.loadSlot (slot src c.sender)<R-1 → Separate A src c.sender)
    (sep : Separation A) (book : Books A s b) (fit : total b<R) (before : Auth.TwinWf s)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s
      [.word src,.word dst,.word value]=some (.returned post out)) : Auth.TwinWf post := by
  let old := s.loadSlot (slot src c.sender)
  obtain ⟨allowed,sn,dn,enough,_,_⟩ := actualTransferFromAt c ctx s post A b src dst value out xw yw cw vf X Y oldFit apart sep book fit run
  have cn (finite : old<R-1) : c.sender≠0 := by
    intro zero
    have rejected := publicDeniedAt c ctx s src dst old value xw yw cw vf rfl oldFit _
      (.charge finite (.zero (allowed finite) (.inr zero)))
    rw [run] at rejected
    cases rejected
  obtain ⟨found,called,_,stored,tran⟩ := publicTransferFromFramedAt c ctx s A b src dst value old
    xw yw cw sn dn cn X Y rfl oldFit allowed apart sep book enough fit
  rw [run] at called
  cases called
  constructor
  · rw [stored]
    exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ (afterSpendWf _ _ _ _ _ before.1))
  · rw [tran]
    exact before.2
end Trading38.Allowance
