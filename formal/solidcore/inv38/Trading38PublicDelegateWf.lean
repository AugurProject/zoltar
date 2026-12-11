import Trading38PublicDelegateFramed
import Trading38DelegateSuccess
import Trading38PublicTransferWf
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39

theorem afterSpendWf (s : State) (owner spender old value : Nat) (before : StorageMap.WF s.storage) :
    StorageMap.WF (afterSpend s owner spender old value).storage := by
  unfold afterSpend
  split
  · exact Auth.wfStore _ _ _ before
  · exact before

/-- Successful current delegated transfers preserve well-formed maps; all guards come from the call. -/
theorem actualDelegateWf (s post : State) (A : Nat → Prop) (b : Balances) (src dst caller self value : Nat) (out : List Source.Value)
    (xw : src<2^160) (yw : dst<2^160) (cw : caller<2^160) (vf : value<R) (X : A src) (Y : A dst)
    (oldFit : s.loadSlot (slot src caller)<R) (apart : s.loadSlot (slot src caller)<R-1 → Separate A src caller)
    (sep : Separation A) (book : Books A s b) (fit : total b<R) (before : Auth.TwinWf s)
    (run : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") (Transfer.callContext caller self) s
      [.word src,.word dst,.word value]=some (.returned post out)) : Auth.TwinWf post := by
  let old := s.loadSlot (slot src caller)
  obtain ⟨allowed,sn,dn,enough,_,_⟩ := actualTransferFrom s post A b src dst caller self value out xw yw cw vf X Y oldFit apart sep book fit run
  have cn (finite : old<R-1) : caller≠0 := by
    intro zero
    have rejected := publicDenied s src dst caller self old value xw yw cw vf rfl oldFit _
      (.charge finite (.zero (allowed finite) (.inr zero)))
    rw [run] at rejected
    cases rejected
  obtain ⟨found,called,_,stored,tran⟩ := publicTransferFromFramed s A b src dst value caller self old
    xw yw cw sn dn cn X Y rfl oldFit allowed apart sep book enough fit
  rw [run] at called
  cases called
  constructor
  · rw [stored]
    exact Auth.afterToWf _ _ _ (Auth.afterFromWf _ _ _ (afterSpendWf _ _ _ _ _ before.1))
  · rw [tran]
    exact before.2
end Trading38.Allowance
