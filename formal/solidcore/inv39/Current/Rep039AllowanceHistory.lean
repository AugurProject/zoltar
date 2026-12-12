import Rep039DelegateWf
import Rep039ApprovalHistory
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.AllowanceHistory
open Inv39 Rep039.Allowance

/-- The participating allowance pairs are fixed by the history footprint, not by readback assumptions. -/
inductive Call (A : Nat → Prop) (P : Nat → Nat → Prop) (s : State) (b : Balances) : State → Balances → Prop where
  | approve (sender self spender amount : Nat) (post : State) (out : List Source.Value)
      (senderFit : sender<2^160) (spenderFit : spender<2^160) (amountFit : amount<R) (pair : P sender spender)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve")
        (Rep039.Burn.callContext sender self) s [.word spender,.word amount]=some (.returned post out)) : Call A P s b post b
  | delegate (src dst caller self amount : Nat) (post : State) (out : List Source.Value)
      (srcFit : src<2^160) (dstFit : dst<2^160) (callerFit : caller<2^160) (amountFit : amount<R)
      (S : A src) (D : A dst) (pair : P src caller)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "transferFrom")
        (Rep039.Burn.callContext caller self) s [.word src,.word dst,.word amount]=some (.returned post out)) :
      Call A P s b post (move src dst amount b)
  | reverted (fuel : Nat) (target : CallTarget) (c : Context) (post : State)
      (args : List Source.Value) (err : RevertData)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? fuel model target c s args=some (.reverted post err)) : Call A P s b post b

theorem Call.linked {A : Nat → Prop} {P : Nat → Nat → Prop} {s post : State} {b next : Balances}
    (step : Call A P s b post next) (sep : SlotSeparation A)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender)
    (book : Books A s b) (wf : StorageMap.WF s.storage) (fit : total b<R) :
    Books A post next ∧ StorageMap.WF post.storage ∧ total next=total b ∧
      post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ post.loadSlot circulating.slot=s.loadSlot circulating.slot := by
  cases step with
  | approve sender self spender amount post out senderFit spenderFit amountFit pair actual =>
    obtain ⟨books,cap,circ⟩ := approvalBooks s post A b sender self spender amount out senderFit spenderFit amountFit (apart _ _ pair) book actual
    exact ⟨books,(approvalWf s post sender self spender amount out senderFit spenderFit amountFit wf actual).1,rfl,cap,circ⟩
  | delegate src dst caller self amount post out srcFit dstFit callerFit amountFit S D pair actual =>
    have oldFit := Rep039.StorageWords.readBound s wf (slot src caller)
    have separate : s.loadSlot (slot src caller)<R-1 → Separate A src caller := fun _=>apart _ _ pair
    obtain ⟨_,enough,_,books,cap,circ⟩ := actualTransferFrom s post A b src dst caller self amount out srcFit dstFit callerFit amountFit S D oldFit separate sep book fit actual
    exact ⟨books,actualDelegateWf s post A b src dst caller self amount out srcFit dstFit callerFit amountFit S D separate sep book fit wf actual,
      movePreserves _ _ _ _ enough,cap,circ⟩
  | reverted fuel target c post args err actual =>
    have same := Rep039.Rollback.call model fuel target c s post args err actual
    subst post
    exact ⟨book,wf,rfl,rfl,rfl⟩

inductive Execution (A : Nat → Prop) (P : Nat → Nat → Prop) : State → Balances → State → Balances → Prop where
  | nil (s : State) (b : Balances) : Execution A P s b s b
  | cons {s mid post : State} {b next final : Balances}
      (first : Call A P s b mid next) (rest : Execution A P mid next post final) : Execution A P s b post final

/-- All prefix readiness follows from one initial word/storage invariant and a fixed separated footprint. -/
theorem Execution.linked {A : Nat → Prop} {P : Nat → Nat → Prop} {s post : State} {b final : Balances}
    (execution : Execution A P s b post final) (sep : SlotSeparation A)
    (apart : ∀ owner spender,P owner spender → Separate A owner spender) :
    Books A s b → StorageMap.WF s.storage → total b<R →
      Books A post final ∧ StorageMap.WF post.storage ∧ total final=total b ∧
        post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ post.loadSlot circulating.slot=s.loadSlot circulating.slot ∧
        ∀ key,post.loadSlot key<R := by
  induction execution with
  | nil s b =>
    intro book wf _
    exact ⟨book,wf,rfl,rfl,rfl,Rep039.StorageWords.readBound s wf⟩
  | cons first _ ih =>
    intro book wf fit
    obtain ⟨midBooks,midWf,midTotal,midCap,midCirc⟩ := first.linked sep apart book wf fit
    obtain ⟨books,wordMap,totalEq,cap,circ,words⟩ := ih midBooks midWf (by rw [midTotal]; exact fit)
    exact ⟨books,wordMap,totalEq.trans midTotal,cap.trans midCap,circ.trans midCirc,words⟩
end Rep039.AllowanceHistory
