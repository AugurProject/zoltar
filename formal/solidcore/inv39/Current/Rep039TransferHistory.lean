import Rep039CallHistory
import Rep039TransferSelector
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.TransferHistory
open Inv39
abbrev model := Rep039.History.model
abbrev observed := Rep039.History.observed

inductive Call (A : Nat → Prop) (s : State) (b : Balances) : Change → State → Balances → Prop where
  | prior {change : Change} {post : State} {next : Balances}
      (actual : Rep039.History.Call A s b change post next) : Call A s b change post next
  | transfer (src dst amount self : Nat) (post : State) (out : List Source.Value)
      (sv : src<2^160) (dv : dst<2^160) (amountFit : amount<R) (S : A src) (D : A dst)
      (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "transfer")
        (Rep039.Burn.callContext src self) s [.word dst,.word amount]=some (.returned post out)) :
      Call A s b .unchanged post (move src dst amount b)

theorem Call.linked {A : Nat → Prop} {s post : State} {b next : Balances} {change : Change}
    (step : Call A s b change post next) (sep : SlotSeparation A) (book : Books A s b)
    (solvent : total b≤s.loadSlot theoretical.slot) (fit : s.loadSlot theoretical.slot<R) :
    Books A post next ∧ total next≤post.loadSlot theoretical.slot ∧ post.loadSlot theoretical.slot<R ∧
      change.apply (observed s)=some (observed post) := by
  cases step with
  | prior actual => exact actual.linked sep book solvent fit
  | transfer src dst amount self post out sv dv amountFit S D actual =>
    obtain ⟨_,books,_,cap,circ⟩ := Rep039.Transfer.successfulTransfer s post A b src dst amount self out sv dv amountFit S D sep book (lt_of_le_of_lt solvent fit) actual
    refine ⟨books,?_,cap ▸ fit,?_⟩
    · rw [←books.issued,circ,book.issued,cap]
      exact solvent
    · simp [Change.apply,observed,Rep039.History.observed,cap,circ]

inductive Execution (A : Nat → Prop) : State → Balances → List Change → State → Balances → Prop where
  | nil (s : State) (b : Balances) : Execution A s b [] s b
  | cons {s mid post : State} {b next final : Balances} {change : Change} {tail : List Change}
      (first : Call A s b change mid next) (rest : Execution A mid next tail post final) :
      Execution A s b (change::tail) post final

theorem Execution.ofPrior {A : Nat → Prop} {s post : State} {b final : Balances} {changes : List Change}
    (execution : Rep039.History.Execution A s b changes post final) : Execution A s b changes post final := by
  induction execution with
  | nil s b => exact .nil s b
  | cons first _ ih => exact .cons (.prior first) ih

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
  simpa only [observed,Rep039.History.observed,Nat.zero_add] using accountingHistory _ 0 (observed s) (observed post) changes start observedSolvent run
end Rep039.TransferHistory
