import Rep039ApprovalWf
import Rep039Rollback
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.ApprovalHistory
open Inv39 Rep039.Allowance

/-- Normal approvals have only decoded ABI, participation separation and actual-call premises. -/
inductive Call (A : Nat → Prop) (s : State) : State → Prop where
  | approve (sender self spender amount : Nat) (post : State) (out : List Source.Value)
      (senderFit : sender<2^160) (spenderFit : spender<2^160) (amountFit : amount<R)
      (separate : Separate A sender spender)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "approve")
        (Rep039.Burn.callContext sender self) s [.word spender,.word amount]=some (.returned post out)) : Call A s post
  | reverted (fuel : Nat) (target : CallTarget) (c : Context) (post : State)
      (args : List Source.Value) (err : RevertData)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? fuel model target c s args=some (.reverted post err)) : Call A s post

theorem Call.linked {A : Nat → Prop} {s post : State} {b : Balances} (step : Call A s post)
    (book : Books A s b) (wf : StorageMap.WF s.storage) :
    Books A post b ∧ StorageMap.WF post.storage ∧
      post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ post.loadSlot circulating.slot=s.loadSlot circulating.slot := by
  cases step with
  | approve sender self spender amount post out senderFit spenderFit amountFit separate actual =>
    obtain ⟨books,cap,circ⟩ := approvalBooks s post A b sender self spender amount out senderFit spenderFit amountFit separate book actual
    exact ⟨books,(approvalWf s post sender self spender amount out senderFit spenderFit amountFit wf actual).1,cap,circ⟩
  | reverted fuel target c post args err actual =>
    have same := Rep039.Rollback.call model fuel target c s post args err actual
    subst post
    exact ⟨book,wf,rfl,rfl⟩

inductive Execution (A : Nat → Prop) : State → State → Prop where
  | nil (s : State) : Execution A s s
  | cons {s mid post : State} (first : Call A s mid) (rest : Execution A mid post) : Execution A s post

/-- One initial ledger and storage invariant derive all later word bounds, without per-step allowance readback premises. -/
theorem Execution.linked {A : Nat → Prop} {s post : State} {b : Balances} (execution : Execution A s post) :
    Books A s b → StorageMap.WF s.storage →
      Books A post b ∧ StorageMap.WF post.storage ∧
        post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ post.loadSlot circulating.slot=s.loadSlot circulating.slot ∧
        ∀ key,post.loadSlot key<R := by
  induction execution with
  | nil s =>
    intro book wf
    exact ⟨book,wf,rfl,rfl,Rep039.StorageWords.readBound s wf⟩
  | cons first _ ih =>
    intro book wf
    obtain ⟨midBooks,midWf,midCap,midCirc⟩ := first.linked book wf
    obtain ⟨finalBooks,finalWf,cap,circ,words⟩ := ih midBooks midWf
    exact ⟨finalBooks,finalWf,cap.trans midCap,circ.trans midCirc,words⟩
end Rep039.ApprovalHistory
