import Rep039TransferRejected
open SolidCore.Solidity SolidCore.Solidity.Source Inv32Division
namespace Rep039.Transfer
open Inv39

/-- Source success derives both nonzero endpoints and sufficient physical debit balance. -/
theorem successfulTransfer (s post : State) (A : Nat → Prop) (b : Balances) (src dst amount self : Nat)
    (out : List Source.Value) (sv : src<2^160) (dv : dst<2^160) (amountFit : amount<R)
    (S : A src) (D : A dst) (sep : SlotSeparation A) (book : Books A s b) (fit : total b<R)
    (actual : TypeCheck.CheckedContract.callTargetWithContext? 50000 model (.name "transfer")
      (Rep039.Burn.callContext src self) s [.word dst,.word amount]=some (.returned post out)) :
    out=[.word 1] ∧ Books A post (move src dst amount b) ∧ amount≤balance src b ∧
      post.loadSlot theoretical.slot=s.loadSlot theoretical.slot ∧ post.loadSlot circulating.slot=s.loadSlot circulating.slot := by
  have endpoints : ¬Motion.invalidEndpoint .transfer src dst := by
    intro invalid
    have failed := transferRejected s src dst amount self sv dv amountFit _ (.zero invalid)
    rw [actual] at failed
    cases failed
  have sn : src≠0 := by intro zero;exact endpoints (.inl zero)
  have dn : dst≠0 := by intro zero;exact endpoints (.inr ⟨rfl,zero⟩)
  have enough : amount≤balance src b := by
    by_contra! low
    have insufficient : s.loadSlot (balanceSlot src)<amount := by rw [book.balances src S];exact low
    have failed := transferRejected s src dst amount self sv dv amountFit _ (.low sn dn insufficient)
    rw [actual] at failed
    cases failed
  obtain ⟨_,run,books,cap⟩ := publicTransfer s A b src dst amount self sv dv sn dn S D sep book enough fit
  rw [actual] at run
  cases run
  refine ⟨rfl,books,enough,cap,?_⟩
  rw [books.issued,movePreserves _ _ _ _ enough,←book.issued]
end Rep039.Transfer
