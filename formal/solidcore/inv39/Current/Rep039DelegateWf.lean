import Rep039PublicDelegateFramed
import Rep039DelegateSuccess
import Rep039StorageWords
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Allowance
open Inv39

theorem afterSpendWf (s : State) (owner spender old value : Nat) (wf : StorageMap.WF s.storage) :
    StorageMap.WF (afterSpend s owner spender old value).storage := by
  unfold afterSpend
  split
  · exact Rep039.StorageWords.wfStore _ _ _ wf
  · exact wf

theorem actualDelegateWf (s post : State) (A : Nat → Prop) (b : Balances) (src dst caller self v : Nat) (out : List Source.Value)
    (xw : src<2^160) (yw : dst<2^160) (sw : caller<2^160) (vf : v<R) (X : A src) (Y : A dst)
    (separate : s.loadSlot (slot src caller)<R-1 → Separate A src caller)
    (sep : SlotSeparation A) (book : Books A s b) (fit : total b<R) (wf : StorageMap.WF s.storage)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "transferFrom") (Rep039.Burn.callContext caller self) s [.word src,.word dst,.word v]=some (.returned post out)) :
    StorageMap.WF post.storage := by
  have oldFit := Rep039.StorageWords.readBound s wf (slot src caller)
  let old := s.loadSlot (slot src caller)
  have succeeds : ∀ e, ¬Failure s src dst caller old v e := by
    intro e fail
    have denied := publicDenied s src dst caller self old v xw yw sw vf rfl oldFit _ fail
    rw [actual] at denied; cases denied
  have allowed (bounded : old<R-1) : v≤old := by
    by_contra! low
    exact succeeds _ (.charge bounded (.short low))
  have both (bounded : old<R-1) : src≠0 ∧ caller≠0 := by
    have bad : ¬(src=0 ∨ caller=0) := fun z => succeeds _ (.charge bounded (.zero (allowed bounded) z))
    exact ⟨fun z => bad (.inl z),fun z => bad (.inr z)⟩
  have moveOk : ∀ err, ¬Rep039.Transfer.Rejection (afterSpend s src caller old v) src dst v err := by
    intro err rejected
    exact succeeds _ (.move allowed (fun b => (both b).1) (fun b => (both b).2) rejected)
  have xn : src≠0 := fun z => moveOk _ (.zero (.inl z))
  have yn : dst≠0 := fun z => moveOk _ (.zero (.inr ⟨rfl,z⟩))
  have same := framed s A b src caller old v book separate
  have enough : v≤balance src b := by
    by_contra! low
    exact moveOk _ (.low xn yn (by simpa only [same.1.balances src X] using low))
  obtain ⟨q,success,_,_,stored⟩ := publicTransferFromFramed s A b src dst v caller self old xw yw sw xn yn (fun b => (both b).2) X Y rfl oldFit allowed separate sep book enough fit
  rw [actual] at success
  cases success
  rw [stored]
  have fromWf (s : State) (wf : StorageMap.WF s.storage) : StorageMap.WF (ERC20.afterFrom s src v).storage := by
    unfold ERC20.afterFrom
    split <;> exact Rep039.StorageWords.wfStore _ _ _ wf
  have toWf (s : State) (wf : StorageMap.WF s.storage) : StorageMap.WF (ERC20.afterTo s dst v).storage := by
    unfold ERC20.afterTo
    split <;> exact Rep039.StorageWords.wfStore _ _ _ wf
  exact toWf _ (fromWf _ (afterSpendWf _ _ _ _ _ wf))
end Rep039.Allowance
