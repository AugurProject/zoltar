import Rep039BurnRejection
import Rep039MintSuccess
import Rep039Rollback
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.History
open Inv39
abbrev model := Rep039.Burn.model

def observed (s : State) : Supply := ⟨s.loadSlot theoretical.slot,s.loadSlot circulating.slot⟩

/-- Actual decoded calls: owner authentication is explicit; balance/cap guards are derived. -/
inductive Call (A : Nat → Prop) (s : State) (b : Balances) : Change → State → Balances → Prop where
  | mint (sender self account amount : Nat) (post : State) (out : List Source.Value)
      (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
      (valid : account<2^160) (seen : A account) (amountFit : amount<R)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "mint")
        (Rep039.Mint.callContext sender self) s [.word account,.word amount]=some (.returned post out)) :
      Call A s b (.mint amount) post (setBalance account (balance account b+amount) b)
  | burn (sender self account amount : Nat) (post : State) (out : List Source.Value)
      (senderFit : sender<R) (authorized : s.immutable? "zoltar"=some (.word sender))
      (valid : account<2^160) (seen : A account) (amountFit : amount<R)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "burn")
        (Rep039.Burn.callContext sender self) s [.word account,.word amount]=some (.returned post out)) :
      Call A s b (.burn amount) post (setBalance account (balance account b-amount) b)
  | reverted (fuel : Nat) (target : CallTarget) (c : Context) (args : List Source.Value) (post : State) (err : RevertData)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? fuel model target c s args=some (.reverted post err)) :
      Call A s b .unchanged post b

theorem Call.linked {A : Nat → Prop} {s post : State} {b next : Balances} {change : Change}
    (step : Call A s b change post next) (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    Books A post next ∧ total next≤post.loadSlot theoretical.slot ∧ post.loadSlot theoretical.slot<R ∧
      change.apply (observed s)=some (observed post) := by
  cases step with
  | mint sender self account amount post out senderFit authorized valid seen amountFit actual =>
    obtain ⟨_,books,allowed,cap,issued⟩ := Rep039.Mint.successfulMint s post A b sender self account amount out senderFit authorized valid seen amountFit sep book solvent fit actual
    refine ⟨books,?_,cap ▸ fit,?_⟩
    · rw [←books.issued,cap,issued,book.issued]
      exact allowed
    · simp [Change.apply,observed,book.issued,allowed,cap,issued]
  | burn sender self account amount post out senderFit authorized valid seen amountFit actual =>
    obtain ⟨_,books,enough,cap,issued⟩ := Rep039.Burn.successfulBurn s post A b sender self account amount out senderFit authorized valid seen amountFit sep book solvent fit actual
    have covered := le_trans enough (balanceLE account b)
    refine ⟨books,?_,?_,?_⟩
    · rw [←books.issued,cap,issued,book.issued]
      exact Nat.sub_le_sub_right solvent amount
    · rw [cap]
      exact lt_of_le_of_lt (Nat.sub_le _ _) fit
    · simp [Change.apply,observed,book.issued,covered,cap,issued]
  | reverted fuel target c args post err actual =>
    have same := Rep039.Rollback.call model fuel target c s post args err actual
    subst post
    exact ⟨book,solvent,fit,by simp [Change.apply]⟩

inductive Execution (A : Nat → Prop) : State → Balances → List Change → State → Balances → Prop where
  | nil (s : State) (b : Balances) : Execution A s b [] s b
  | cons {s mid post : State} {b next final : Balances} {change : Change} {tail : List Change}
      (first : Call A s b change mid next) (rest : Execution A mid next tail post final) :
      Execution A s b (change::tail) post final

theorem Execution.linked {A : Nat → Prop} {s post : State} {b final : Balances} {changes : List Change}
    (execution : Execution A s b changes post final) (sep : SlotSeparation A) :
    Books A s b → total b≤s.loadSlot theoretical.slot → s.loadSlot theoretical.slot<R →
      Books A post final ∧ total final≤post.loadSlot theoretical.slot ∧ post.loadSlot theoretical.slot<R ∧
        changes.foldlM (fun acc change=>change.apply acc) (observed s)=some (observed post) := by
  induction execution with
  | nil s b =>
    intro book solvent fit
    exact ⟨book,solvent,fit,rfl⟩
  | cons first _ ih =>
    intro book solvent fit
    obtain ⟨midBooks,midSolvent,midFit,one⟩ := first.linked sep book solvent fit
    obtain ⟨finalBooks,finalSolvent,finalFit,run⟩ := ih midBooks midSolvent midFit
    refine ⟨finalBooks,finalSolvent,finalFit,?_⟩
    simpa [List.foldlM,one] using run

/-- No intermediate books, supply bounds or cap/debit readiness witness is assumed. -/
theorem mintBudget {A : Nat → Prop} {s post : State} {b final : Balances} {changes : List Change}
    (execution : Execution A s b changes post final) (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    post.loadSlot theoretical.slot-post.loadSlot circulating.slot=
        (s.loadSlot theoretical.slot-s.loadSlot circulating.slot)-(changes.map Change.minted).sum ∧
      (changes.map Change.minted).sum≤s.loadSlot theoretical.slot-s.loadSlot circulating.slot := by
  obtain ⟨_,_,_,run⟩ := execution.linked sep book solvent fit
  have observedSolvent : (observed s).circulating≤(observed s).theoretical := by
    change s.loadSlot circulating.slot≤s.loadSlot theoretical.slot
    rw [book.issued]
    exact solvent
  have start : (observed s).theoretical+0=
      ((observed s).theoretical-(observed s).circulating)+(observed s).circulating := by
    simpa only [Nat.add_zero] using (Nat.sub_add_cancel observedSolvent).symm
  simpa only [observed,Nat.zero_add] using accountingHistory _ 0 (observed s) (observed post) changes start observedSolvent run
end Rep039.History
