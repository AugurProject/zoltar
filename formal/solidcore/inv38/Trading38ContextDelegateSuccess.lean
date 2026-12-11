import Trading38ContextDelegateDenied
import Trading38ContextDelegateFramed
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Trading38.Allowance
open Inv39
theorem actualTransferFromAt (c : Context) (ctx : PublicContext c) (s post : State) (A : Nat → Prop) (b : Balances) (src dst v : Nat) (out : List Source.Value)
    (xw : src<2^160) (yw : dst<2^160) (sw : c.sender<2^160) (vf : v<R) (X : A src) (Y : A dst)
    (oldFit : s.loadSlot (slot src c.sender)<R) (separate : s.loadSlot (slot src c.sender)<R-1 → Separate A src c.sender)
    (sep : Separation A) (book : Books A s b) (fit : total b<R)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 pairModel (.name "transferFrom") c s [.word src,.word dst,.word v]=some (.returned post out)) :
    (s.loadSlot (slot src c.sender)<R-1 → v≤s.loadSlot (slot src c.sender)) ∧ src≠0 ∧ dst≠0 ∧ v≤balance src b ∧ Books A post (move src dst v b) ∧ post.storage=(afterTo (afterFrom (afterSpend s src c.sender (s.loadSlot (slot src c.sender)) v) src v) dst v).storage := by
  let old := s.loadSlot (slot src c.sender)
  have succeeds : ∀ e, ¬Failure s src dst c.sender old v e := by
    intro e fail
    have denied := publicDeniedAt c ctx s src dst old v xw yw sw vf rfl oldFit _ fail
    rw [actual] at denied; cases denied
  have allowed (bounded : old<R-1) : v≤old := by
    by_contra! low
    exact succeeds _ (.charge bounded (.short low))
  have both (bounded : old<R-1) : src≠0 ∧ c.sender≠0 := by
    have bad : ¬(src=0 ∨ c.sender=0) := fun z => succeeds _ (.charge bounded (.zero (allowed bounded) z))
    exact ⟨fun z => bad (.inl z),fun z => bad (.inr z)⟩
  have moveOk : ∀ err, ¬Transfer.Rejection (afterSpend s src c.sender old v) src dst v err := by
    intro err rejected
    exact succeeds _ (.move allowed (fun b => (both b).1) (fun b => (both b).2) rejected)
  have xn : src≠0 := fun z => moveOk _ (.zero (.inl z))
  have yn : dst≠0 := fun z => moveOk _ (.zero (.inr ⟨rfl,z⟩))
  have same := framed s A b src c.sender old v book separate
  have enough : v≤balance src b := by
    by_contra! low
    exact moveOk _ (.low xn yn (by simpa only [same.balances src X] using low))
  obtain ⟨q,success,books,stored,_⟩ := publicTransferFromFramedAt c ctx s A b src dst v old xw yw sw xn yn (fun b => (both b).2) X Y rfl oldFit allowed separate sep book enough fit
  rw [actual] at success; cases success
  exact ⟨allowed,xn,yn,enough,books,stored⟩
end Trading38.Allowance
